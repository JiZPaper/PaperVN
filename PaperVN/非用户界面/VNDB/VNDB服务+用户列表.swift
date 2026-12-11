import Foundation
import Combine

@MainActor
extension VNDB服务 {
    func fetchUserList(
        token: String,
        userID: String,
        filter: 用户列表筛选,
        sort: 用户列表排序 = .lastModified,
        isDescending: Bool = true,
        page: Int = 1,
        forceRefresh: Bool = false
    ) async throws -> 用户列表响应 {
        guard !token.isEmpty, !userID.isEmpty else {
            throw URLError(.userAuthenticationRequired)
        }

        let cacheKey = userListCacheKey(
            userID: userID,
            filter: filter,
            sort: sort,
            isDescending: isDescending,
            page: page
        )
        if !forceRefresh,
           let cached = userListCacheEntry(for: cacheKey),
           isFresh(cached.savedAt, lifetime: userCacheLifetime) {
            return cached.value
        }

        let url = URL(string: "\(baseURL)/ulist")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")

        var body: [String: Any] = [
            "user": userID,
            "fields": userListFields,
            "sort": sort.apiSort,
            "reverse": isDescending,
            "results": 50,
            "page": page
        ]
        if let labelID = filter.labelID {
            body["filters"] = ["label", "=", labelID]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await perform(request, accepting: [200])
        let response = try JSONDecoder().decode(
            用户列表响应.self,
            from: data
        )
        saveUserListCache(response, key: cacheKey)
        return response
    }

    /// 账户里可以作为标签的标签（不含状态与“已投票”）。带上令牌才会返回私有的标签。
    func fetchUserListLabels(token: String, userID: String) async throws -> [用户列表标签信息] {
        struct 响应: Decodable { let labels: [用户列表标签信息] }
        var components = URLComponents(string: "\(baseURL)/ulist_labels")!
        components.queryItems = [URLQueryItem(name: "user", value: userID)]
        var request = URLRequest(url: components.url!)
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        let data = try await perform(request, accepting: [200])
        return try JSONDecoder().decode(响应.self, from: data).labels
            .filter { 用户列表项目.用户列表标签.可作为标签($0.id) }
    }

    func fetchAllUserList(
        token: String,
        userID: String,
        filter: 用户列表筛选 = .all,
        sort: 用户列表排序 = .lastModified,
        isDescending: Bool = true,
        forceRefresh: Bool = false
    ) async throws -> [用户列表项目] {
        // 没登录VNDB时，资料库中的视觉小说就是本地资料库（随 Paper Account 同步）里的
        if token.isEmpty { return 本地资料库.shared.条目.compactMap(\.vndb) }
        var page = 1
        var values: [用户列表项目] = []
        repeat {
            try Task.checkCancellation()
            let response = try await fetchUserList(
                token: token,
                userID: userID,
                filter: filter,
                sort: sort,
                isDescending: isDescending,
                page: page,
                forceRefresh: forceRefresh
            )
            values.append(contentsOf: response.results)
            guard response.more else { break }
            page += 1
        } while page <= 1000
        return 排序用户列表(
            values,
            sort: sort,
            isDescending: isDescending
        )
    }

    func fetchUserLibraryEventMetadata(
        token: String,
        userID: String,
        forceRefresh: Bool = false
    ) async throws -> [VNDB用户资料库活动项目] {
        guard !token.isEmpty, !userID.isEmpty else {
            throw URLError(.userAuthenticationRequired)
        }

        let cacheKey = "user_event_library_v1_\(userID)"
        if !forceRefresh,
           let cached = eventLibraryMemoryCache[cacheKey],
           isFresh(cached.savedAt, lifetime: eventLibraryCacheLifetime) {
            return cached.value
        }
        if !forceRefresh,
           let cached: 缓存条目<[VNDB用户资料库活动项目]> = loadDiskCache(
               key: cacheKey
           ),
           isFresh(cached.savedAt, lifetime: eventLibraryCacheLifetime) {
            eventLibraryMemoryCache[cacheKey] = cached
            return cached.value
        }

        let fields = "id,vn{title,titles{lang,title,latin,official,main}}"
        var page = 1
        var values: [VNDB用户资料库活动项目] = []
        repeat {
            try Task.checkCancellation()
            var request = URLRequest(url: URL(string: "\(baseURL)/ulist")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "user": userID,
                "fields": fields,
                "sort": 用户列表排序.lastModified.rawValue,
                "reverse": true,
                "results": 100,
                "page": page,
                "count": false
            ])

            let data = try await perform(request, accepting: [200])
            let response = try await Task.detached(priority: .userInitiated) {
                try JSONDecoder().decode(
                    VNDB用户资料库活动响应.self,
                    from: data
                )
            }.value
            values.append(contentsOf: response.results)
            guard response.more else { break }
            page += 1
        } while page <= 1000

        let entry = 缓存条目(savedAt: Date(), value: values)
        eventLibraryMemoryCache[cacheKey] = entry
        saveDiskCache(entry, key: cacheKey)
        return values
    }

    func 排序用户列表(
        _ items: [用户列表项目],
        sort: 用户列表排序,
        isDescending: Bool
    ) -> [用户列表项目] {
        guard sort == .averageRating else { return items }
        return items.sorted { lhs, rhs in
            switch (lhs.vn.rating, rhs.vn.rating) {
            case let (lhsRating?, rhsRating?) where lhsRating != rhsRating:
                return isDescending ? lhsRating > rhsRating : lhsRating < rhsRating
            case (.some, nil):
                return true
            case (nil, .some):
                return false
            default:
                let titleOrder = lhs.vn.title.localizedStandardCompare(rhs.vn.title)
                if titleOrder != .orderedSame {
                    return isDescending
                        ? titleOrder == .orderedDescending
                        : titleOrder == .orderedAscending
                }
                return isDescending ? lhs.id > rhs.id : lhs.id < rhs.id
            }
        }
    }

    func prefetchRecentlyChanged(
        _ items: [用户列表项目],
        limit: Int = 4
    ) {
        guard 缓存策略.当前 != .less else { return }
        let effectiveLimit = 缓存策略.当前 == .more ? items.count : limit
        let candidates = items.prefix(effectiveLimit).filter {
            !prefetchedRecentVNIDs.contains($0.id)
        }
        guard !candidates.isEmpty else { return }

        prefetchedRecentVNIDs.formUnion(candidates.map(\.id))
        recentPrefetchTask?.cancel()
        recentPrefetchTask = Task(priority: .background) { [weak self] in
            guard let self else { return }

            for item in candidates {
                guard !Task.isCancelled else { return }

                do {
                    async let detailRequest = fetchVNDetail(vnID: item.id)
                    async let releaseRequest = fetchVNReleases(vnID: item.id)
                    let detail = try await detailRequest
                    _ = try? await releaseRequest
                    await warmImageCache(for: detail, fallback: item)
                } catch is CancellationError {
                    return
                } catch {
                    prefetchedRecentVNIDs.remove(item.id)
                }

                await Task.yield()
            }
        }
    }

    func prefetchVisualNovelGraph(
        vnIDs: [String],
        maximumDepth: Int = 5
    ) {
        guard 缓存策略.当前 == .more else { return }
        var seenRoots = Set<String>()
        let roots = vnIDs.filter { !$0.isEmpty && seenRoots.insert($0).inserted }
        guard !roots.isEmpty else { return }

        graphPrefetchTask?.cancel()
        graphPrefetchTask = Task(priority: .background) { [weak self] in
            guard let self else { return }
            var visitedVNs = Set<String>()
            var visitedCharacters = Set<String>()
            let maxNodesPerRun = 60
            for id in roots {
                guard !Task.isCancelled, visitedVNs.count < maxNodesPerRun else { return }
                await prefetchVisualNovelGraphNode(
                    id: id,
                    depth: 0,
                    maximumDepth: maximumDepth,
                    visitedVNs: &visitedVNs,
                    visitedCharacters: &visitedCharacters,
                    maxNodes: maxNodesPerRun
                )
                await Task.yield()
            }
        }
    }

    private func prefetchVisualNovelGraphNode(
        id: String,
        depth: Int,
        maximumDepth: Int,
        visitedVNs: inout Set<String>,
        visitedCharacters: inout Set<String>,
        maxNodes: Int
    ) async {
        guard !Task.isCancelled,
              visitedVNs.count < maxNodes,
              visitedVNs.insert(id).inserted else {
            return
        }
        guard let detail = try? await fetchVNDetail(vnID: id) else { return }
        await warmImages(for: detail)
        guard depth < maximumDepth, visitedVNs.count < maxNodes else { return }

        var characterIDs: [String] = []
        for va in detail.va ?? [] {
            if visitedCharacters.insert(va.character.id).inserted {
                characterIDs.append(va.character.id)
                if characterIDs.count >= 12 { break }
            }
        }
        for characterID in characterIDs {
            guard !Task.isCancelled, visitedVNs.count < maxNodes else { return }
            if let character = try? await fetchCharacterDetail(
                characterID: characterID
            ) {
                for vn in character.vns ?? [] {
                    guard !Task.isCancelled, visitedVNs.count < maxNodes else { return }
                    await prefetchVisualNovelGraphNode(
                        id: vn.id,
                        depth: depth + 1,
                        maximumDepth: maximumDepth,
                        visitedVNs: &visitedVNs,
                        visitedCharacters: &visitedCharacters,
                        maxNodes: maxNodes
                    )
                }
            }
        }

        for relationID in detail.relations?.map(\.id) ?? [] {
            guard !Task.isCancelled, visitedVNs.count < maxNodes else { return }
            await prefetchVisualNovelGraphNode(
                id: relationID,
                depth: depth + 1,
                maximumDepth: maximumDepth,
                visitedVNs: &visitedVNs,
                visitedCharacters: &visitedCharacters,
                maxNodes: maxNodes
            )
        }
    }

    func warmImages(for detail: 视觉小说详细信息) async {
        let urls = [detail.image?.url]
            .compactMap { $0 }
            + (detail.screenshots ?? []).compactMap { $0.url }
            + (detail.va ?? []).compactMap { $0.character.image?.url }
        for value in urls {
            guard !Task.isCancelled, let url = URL(string: value) else {
                return
            }
            var request = URLRequest(url: url)
            request.cachePolicy = .returnCacheDataElseLoad
            _ = try? await PaperVNConnect网络设置.发送图片请求(
                request,
                session: .shared
            )
        }
    }

    func fetchUserListItem(
        token: String,
        userID: String,
        vnID: String,
        forceRefresh: Bool = false
    ) async throws -> 用户列表项目? {
        if token.isEmpty {
            guard 本地资料库.shared.所有者 != nil else { throw URLError(.userAuthenticationRequired) }
            return 本地资料库.shared.视觉小说条目(vnID: vnID)?.vndb
        }
        guard !userID.isEmpty else {
            throw URLError(.userAuthenticationRequired)
        }

        let cacheKey = userItemCacheKey(userID: userID, vnID: vnID)
        if !forceRefresh,
           let cached = userItemCacheEntry(for: cacheKey),
           isFresh(cached.savedAt, lifetime: userCacheLifetime) {
            return cached.value
        }

        let url = URL(string: "\(baseURL)/ulist")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(
            withJSONObject: [
                "user": userID,
                "filters": ["id", "=", vnID],
                "fields": userListFields,
                "results": 1
            ]
        )

        let data = try await perform(request, accepting: [200])
        let item = try JSONDecoder()
            .decode(用户列表响应.self, from: data)
            .results
            .first
        saveUserItemCache(item, key: cacheKey)
        return item
    }

    func loadCachedUserListItem(
        userID: String,
        vnID: String
    ) -> 用户列表项目? {
        if userID.isEmpty {
            return 本地资料库.shared.视觉小说条目(vnID: vnID)?.vndb
        }
        return userItemCacheEntry(
            for: userItemCacheKey(userID: userID, vnID: vnID)
        )?.value
    }


    func ensureListWritePermission(token: String) async throws {
        guard !token.isEmpty else {
            throw VNDB服务错误.token无效
        }
        guard !validatedListWriteTokens.contains(token) else { return }

        let url = URL(string: "\(baseURL)/authinfo")!
        var request = URLRequest(url: url)
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")

        let data = try await perform(request, accepting: [200])
        let authInfo = try JSONDecoder().decode(Token权限信息.self, from: data)
        guard authInfo.permissions.contains("listwrite") else {
            throw VNDB服务错误.缺少资料库写入权限
        }
        validatedListWriteTokens.insert(token)
    }

    func updateUserListEntry(
        token: String,
        vnID: String,
        status: 用户列表筛选?,
        vote: Int?,
        updateVote: Bool,
        started: String?,
        updateStarted: Bool,
        finished: String?,
        updateFinished: Bool,
        existingLabels: [用户列表项目.用户列表标签],
        addedTagIDs: Set<Int> = [],
        removedTagIDs: Set<Int> = []
    ) async throws {
        var values: [String: Any] = [:]

        if let statusID = status?.labelID {
            let retainedLabels = Set(existingLabels
                .map(\.id)
                .filter { !(1...5).contains($0) && $0 != 0 && $0 != 7 })
                .union(addedTagIDs)
                .subtracting(removedTagIDs)
            values["labels"] = Array(retainedLabels.union([statusID])).sorted()
        } else {
            // 状态不变时只加上、去掉改动的标签，不覆盖PaperVN不认识的标签
            if !addedTagIDs.isEmpty { values["labels_set"] = addedTagIDs.sorted() }
            if !removedTagIDs.isEmpty { values["labels_unset"] = removedTagIDs.sorted() }
        }
        if updateVote {
            values["vote"] = vote ?? NSNull()
        }
        if updateStarted {
            values["started"] = started ?? NSNull()
        }
        if updateFinished {
            values["finished"] = finished ?? NSNull()
        }

        guard !values.isEmpty else { return }
        try await patchUserList(token: token, vnID: vnID, values: values)
    }

    /// 回退时把作品整条写回：标签（含状态）、评分、日期与备注都按给定的值，资料库里没有这部作品时会加进去。
    func restoreUserListEntry(
        token: String,
        vnID: String,
        labels: [Int],
        vote: Int?,
        started: String?,
        finished: String?,
        notes: String?
    ) async throws {
        try await patchUserList(
            token: token,
            vnID: vnID,
            values: [
                "labels": Array(Set(labels)).sorted(),
                "vote": vote ?? NSNull(),
                "started": started ?? NSNull(),
                "finished": finished ?? NSNull(),
                "notes": notes ?? NSNull(),
            ]
        )
    }

    /// 一批作品在VNDB上的资料库条目信息，每次最多查100部。VNDB里没有的作品不在结果中。
    func fetchUserListDetails(vnIDs: [String]) async throws -> [String: 用户列表项目.用户列表详细信息] {
        struct 编号: Decodable { let id: String }
        struct 响应<Row: Decodable>: Decodable { let results: [Row] }
        var result: [String: 用户列表项目.用户列表详细信息] = [:]
        let ids = Array(Set(vnIDs)).sorted()
        for start in stride(from: 0, to: ids.count, by: 100) {
            let batch = Array(ids[start..<min(start + 100, ids.count)])
            var request = URLRequest(url: URL(string: "\(baseURL)/vn")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "filters": batch.count == 1 ? ["id", "=", batch[0]] as [Any] : ["or"] + batch.map { ["id", "=", $0] as [Any] },
                "fields": "id,title,titles{lang,title,latin,official,main},image{url,thumbnail,dims,sexual,violence},rating,votecount,released",
                "results": 100,
            ] as [String: Any])
            let data = try await perform(request, accepting: [200])
            // 同一份结果按顺序解出编号和作品信息
            let keys = try JSONDecoder().decode(响应<编号>.self, from: data).results
            let values = try JSONDecoder().decode(响应<用户列表项目.用户列表详细信息>.self, from: data).results
            for (key, value) in zip(keys, values) { result[key.id] = value }
        }
        return result
    }

    /// 资料库条目需要的作品信息（不需要登录）。没登录VNDB时把作品加入本地资料库用。
    func fetchUserListDetails(vnID: String) async throws -> 用户列表项目.用户列表详细信息 {
        struct 响应: Decodable { let results: [用户列表项目.用户列表详细信息] }
        var request = URLRequest(url: URL(string: "\(baseURL)/vn")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "filters": ["id", "=", vnID],
            "fields": "title,titles{lang,title,latin,official,main},image{url,thumbnail,dims,sexual,violence},rating,votecount,released",
        ])
        let data = try await perform(request, accepting: [200])
        guard let details = try JSONDecoder().decode(响应.self, from: data).results.first else {
            throw URLError(.fileDoesNotExist)
        }
        return details
    }

    func updateUserStatus(
        token: String,
        vnID: String,
        status: 用户列表筛选,
        existingLabels: [用户列表项目.用户列表标签]
    ) async throws {
        guard let statusID = status.labelID else { return }

        let retainedLabels = existingLabels
            .map(\.id)
            .filter { !(1...5).contains($0) && $0 != 0 && $0 != 7 }
        let labels = Array(Set(retainedLabels + [statusID])).sorted()

        try await patchUserList(
            token: token,
            vnID: vnID,
            values: ["labels": labels]
        )
    }

    func updateUserVote(
        token: String,
        vnID: String,
        vote: Int?
    ) async throws {
        try await patchUserList(
            token: token,
            vnID: vnID,
            values: ["vote": vote ?? NSNull()]
        )
    }

    func deleteUserListEntry(
        token: String,
        vnID: String
    ) async throws {
        // 没登录VNDB：只从本地资料库删除，登录VNDB后再同步过去
        if token.isEmpty {
            本地资料库.shared.本地删除视觉小说(vnID: vnID)
            NotificationCenter.default.post(name: .paperVNLibraryDidChange, object: vnID)
            return
        }
        try await ensureListWritePermission(token: token)
        // 记下在 PaperVN 中删除的作品：Bangumi 删不掉收藏，导入 Bangumi 的视觉小说时不能再把它加回来
        本地资料库.shared.记录已删除视觉小说([本地资料库条目.视觉小说ID(vnID)])

        let url = URL(string: "\(baseURL)/ulist/\(vnID)")!
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        _ = try await perform(request, accepting: [204])
        invalidateUserCaches()
        NotificationCenter.default.post(
            name: .paperVNLibraryDidChange,
            object: vnID
        )
    }

    func updateReleaseSelection(
        token: String,
        existingReleaseIDs: [String],
        selectedReleaseID: String?
    ) async throws {
        // 发行版本只记录在VNDB上
        guard !token.isEmpty else { return }
        try await ensureListWritePermission(token: token)

        for releaseID in existingReleaseIDs where releaseID != selectedReleaseID {
            try await deleteRelease(token: token, releaseID: releaseID)
        }

        if let selectedReleaseID {
            let url = URL(string: "\(baseURL)/rlist/\(selectedReleaseID)")!
            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.setValue(
                "application/json",
                forHTTPHeaderField: "Content-Type"
            )
            request.setValue(
                "Token \(token)",
                forHTTPHeaderField: "Authorization"
            )
            request.httpBody = try JSONSerialization.data(
                withJSONObject: ["status": 2]
            )
            _ = try await perform(request, accepting: [204])
        }

        invalidateUserCaches()
    }

}
