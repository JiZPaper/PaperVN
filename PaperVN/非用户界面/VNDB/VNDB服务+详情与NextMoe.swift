import Foundation

@MainActor
extension VNDB服务 {
    func fetchVNDetail(
        vnID: String,
        forceRefresh: Bool = false
    ) async throws -> 视觉小说详细信息 {
        if NextMoe内容设置.已启用 {
            do {
                return try await fetchNextMoeVNDetail(
                    vnID: vnID,
                    forceRefresh: forceRefresh
                )
            } catch {
                try Task.checkCancellation()
            }
        }
        let cacheKey = visualNovelCacheKey(vnID)
        if !forceRefresh,
           let cached = visualNovelCacheEntry(for: cacheKey),
           isFresh(cached.savedAt, lifetime: detailCacheLifetime) {
            return cached.value
        }
        try Task.checkCancellation()

        let url = URL(string: "\(baseURL)/vn")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        if forceRefresh {
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let fields = """
        title,titles{lang,title,latin,official,main},aliases,olang,devstatus,released,\
        languages,platforms,image{id,url,thumbnail,dims,sexual,violence},\
        length,length_minutes,length_votes,description,rating,votecount,\
        tags{id,name,rating,spoiler,lie,category},\
        developers{id,name,original},\
        screenshots{id,url,thumbnail,sexual,violence},\
        relations{relation,relation_official,id,title,titles{lang,title,latin,official,main},image{url,thumbnail,sexual,violence}},\
        staff{eid,role,note,id,name,original},\
        va{note,staff{id,name,original},character{id,name,original,aliases,image{url,sexual,violence}}},\
        extlinks{url,label,name}
        """
        request.httpBody = try JSONSerialization.data(
            withJSONObject: [
                "filters": ["id", "=", vnID],
                "fields": fields,
                "results": 1
            ]
        )

        let data = try await perform(request, accepting: [200])
        try Task.checkCancellation()
        let detail = try await Task.detached(priority: .userInitiated) {
            try JSONDecoder()
                .decode(VNDB视觉小说详情响应.self, from: data)
                .results
                .first
        }.value
        try Task.checkCancellation()
        guard let detail else {
            throw URLError(.resourceUnavailable)
        }
        saveVisualNovelCache(detail, key: cacheKey)
        return detail
    }

    func fetchVNEventMetadata(
        vnIDs: [String],
        forceRefresh: Bool = false
    ) async throws -> [VNDB视觉小说活动元数据] {
        let ids = Array(Set(vnIDs.filter { !$0.isEmpty }))
        guard !ids.isEmpty else { return [] }

        var values: [String: VNDB视觉小说活动元数据] = [:]
        var missingIDs: [String] = []
        for id in ids {
            let key = "vn_event_metadata_v1_\(id)"
            if !forceRefresh,
               let cached = eventMetadataMemoryCache[key],
               isFresh(cached.savedAt, lifetime: eventMetadataCacheLifetime) {
                values[id] = cached.value
            } else if !forceRefresh,
                      let cached: 缓存条目<VNDB视觉小说活动元数据> = loadDiskCache(
                          key: key
                      ),
                      isFresh(cached.savedAt, lifetime: eventMetadataCacheLifetime) {
                eventMetadataMemoryCache[key] = cached
                values[id] = cached.value
            } else {
                missingIDs.append(id)
            }
        }

        let fields = "id,title,titles{lang,title,latin,official,main},aliases,va{staff{name,original}}"
        var start = 0
        while start < missingIDs.count {
            try Task.checkCancellation()
            let end = min(start + 100, missingIDs.count)
            let chunk = Array(missingIDs[start..<end])
            var request = URLRequest(url: URL(string: "\(baseURL)/vn")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if forceRefresh {
                request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
                request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "filters": ["id", "in", chunk],
                "fields": fields,
                "results": chunk.count,
                "count": false
            ])

            let data = try await perform(request, accepting: [200])
            let details = try await Task.detached(priority: .userInitiated) {
                try JSONDecoder()
                    .decode(VNDB视觉小说活动元数据响应.self, from: data)
                    .results
            }.value
            for detail in details {
                values[detail.id] = detail
                let entry = 缓存条目(savedAt: Date(), value: detail)
                eventMetadataMemoryCache["vn_event_metadata_v1_\(detail.id)"] = entry
                saveDiskCache(entry, key: "vn_event_metadata_v1_\(detail.id)")
            }
            start = end
        }

        return ids.compactMap { values[$0] }
    }

    func loadCachedVNDetail(vnID: String) -> 视觉小说详细信息? {
        if NextMoe内容设置.已启用,
           let nextMoe = visualNovelCacheEntry(for: "nextmoe_vn_detail_v1_\(vnID)")?.value {
            return nextMoe
        }
        return visualNovelCacheEntry(
            for: visualNovelCacheKey(vnID)
        )?.value
    }

    /// 轻量批量读取视觉小说卡片摘要（详情页“相关”、为你推荐、Today 补齐未在本地名称库命中的少量条目）。
    /// 直接走 VNDBServices 并发管道，不进入探索服务的全局串行队列，也只拉取卡片展示所需字段。
    func fetchVisualNovelSummaries(ids: [String]) async throws -> [探索视觉小说] {
        let uniqueIDs = Array(Set(ids.filter { !$0.isEmpty }))
        guard !uniqueIDs.isEmpty else { return [] }

        let fields = """
        id,title,alttitle,titles{lang,title,latin,official,main},released,\
        image{id,url,thumbnail,dims,sexual,violence},rating,votecount
        """
        var byID: [String: 探索视觉小说] = [:]
        for start in stride(from: 0, to: uniqueIDs.count, by: 100) {
            try Task.checkCancellation()
            let chunk = Array(uniqueIDs[start..<min(start + 100, uniqueIDs.count)])
            var request = URLRequest(url: URL(string: "\(baseURL)/vn")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "filters": chunk.count == 1
                    ? ["id", "=", chunk[0]]
                    : ["or"] + chunk.map { ["id", "=", $0] as [Any] },
                "fields": fields,
                "results": chunk.count,
                "count": false
            ])
            let data = try await perform(request, accepting: [200])
            try Task.checkCancellation()
            let page = try JSONDecoder().decode(探索页面<探索视觉小说>.self, from: data)
            for item in page.results {
                byID[item.id] = item
            }
        }
        return ids.compactMap { byID[$0] }
    }

    func warmImageCache(
        for detail: 视觉小说详细信息,
        fallback item: 用户列表项目
    ) async {
        var urls: [String] = []

        if let cover = detail.image?.url ?? detail.image?.thumbnail
            ?? item.vn.image?.url ?? item.vn.image?.thumbnail {
            urls.append(cover)
        }
        urls.append(contentsOf: (detail.screenshots ?? []).prefix(2).compactMap {
            $0.url ?? $0.thumbnail
        })
        urls.append(contentsOf: (detail.va ?? []).prefix(2).compactMap {
            $0.character.image?.url
        })

        for urlString in urls {
            guard !Task.isCancelled, let url = URL(string: urlString) else {
                return
            }
            var request = URLRequest(url: url)
            request.cachePolicy = .returnCacheDataElseLoad
            request.timeoutInterval = 20
            _ = try? await PaperVNConnect网络设置.发送图片请求(
                request,
                session: .shared
            )
        }
    }

    func fetchVNReleases(
        vnID: String,
        forceRefresh: Bool = false
    ) async throws -> [视觉小说发行版本] {
        if NextMoe内容设置.已启用 {
            do {
                return try await fetchNextMoeVNReleases(
                    vnID: vnID,
                    forceRefresh: forceRefresh
                )
            } catch {
                try Task.checkCancellation()
            }
        }
        let cacheKey = releaseCacheKey(vnID)
        if !forceRefresh,
           let cached = releaseCacheEntry(for: cacheKey),
           isFresh(cached.savedAt, lifetime: releaseCacheLifetime) {
            return cached.value
        }

        let url = URL(string: "\(baseURL)/release")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        if forceRefresh {
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(
            withJSONObject: [
                "filters": ["vn", "=", ["id", "=", vnID]],
                "fields": "title,alttitle,released,languages{lang,title,latin,mtl,main},platforms,official,vns{id,rtype}",
                "sort": "released",
                "reverse": true,
                "results": 100
            ]
        )

        struct 发行版本响应: Codable {
            let results: [视觉小说发行版本]
        }

        let data = try await perform(request, accepting: [200])
        let releases = try JSONDecoder()
            .decode(发行版本响应.self, from: data)
            .results
        saveReleaseCache(releases, key: cacheKey)
        return releases
    }

    func loadCachedVNReleases(vnID: String) -> [视觉小说发行版本]? {
        releaseCacheEntry(for: releaseCacheKey(vnID))?.value
    }

    static let nextMoeBaseURL = URL(string: "https://api.nextmoe.dev/v2/catalog")!
    static let nextMoeWorkIncludes = "titles,refs,intros,relations,credits,releases,ratings,tags,covers,screenshots,characters,companies,platforms,links"

    func nextMoeVNDBReference(for vnID: String) -> String {
        "vndb:" + vnID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func nextMoeCharacterReference(for characterID: String) -> String {
        "vndb:" + characterID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func nextMoeRequest(
        path: String,
        query: [URLQueryItem] = []
    ) async throws -> Data {
        var components = URLComponents(
            url: Self.nextMoeBaseURL.appending(path: path),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = query
        guard let url = components?.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        request.setValue(
            "Bearer \(try await 鲲Galgame账户.有效NextMoe访问令牌())",
            forHTTPHeaderField: "Authorization"
        )
        let (data, response) = try await PaperVNConnect网络设置.发送请求(
            request,
            session: session
        )
        switch response.statusCode {
        case 200...299:
            return data
        case 401:
            throw VNDB服务错误.NextMoe令牌无效
        case 403:
            throw VNDB服务错误.NextMoe权限不足
        case 429:
            throw VNDB服务错误.NextMoe请求过于频繁
        case 500, 502, 503, 504:
            throw VNDB服务错误.NextMoe服务暂时不可用
        default:
            let message = String(data: data, encoding: .utf8)
                ?? HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
            throw VNDB服务错误.NextMoe请求失败(
                statusCode: response.statusCode,
                message: message
            )
        }
    }

    func nextMoeList(
        query: [URLQueryItem]
    ) async throws -> NextMoe列表<NextMoe作品> {
        try await nextMoeList(path: "works", query: query)
    }

    func nextMoeList<Item: Decodable & Sendable>(
        path: String,
        query: [URLQueryItem]
    ) async throws -> NextMoe列表<Item> {
        let data = try await nextMoeRequest(path: path, query: query)
        return try JSONDecoder().decode(
            NextMoe列表<Item>.self,
            from: data
        )
    }

    func fetchNextMoeVNDetail(
        vnID: String,
        forceRefresh: Bool
    ) async throws -> 视觉小说详细信息 {
        let key = "nextmoe_vn_detail_v1_\(vnID)"
        if !forceRefresh,
           let cached = visualNovelCacheEntry(for: key),
           isFresh(cached.savedAt, lifetime: detailCacheLifetime) {
            return cached.value
        }

        let list = try await nextMoeList(query: [
            URLQueryItem(name: "refs", value: nextMoeVNDBReference(for: vnID)),
            URLQueryItem(name: "include", value: "refs"),
            URLQueryItem(name: "nsfw", value: "true")
        ])
        guard let workID = list.items.first?.id else {
            throw URLError(.resourceUnavailable)
        }
        let data = try await nextMoeRequest(
            path: "works/\(workID)",
            query: [
                URLQueryItem(name: "include", value: Self.nextMoeWorkIncludes),
                URLQueryItem(name: "nsfw", value: "true")
            ]
        )
        let work = try JSONDecoder().decode(NextMoe作品.self, from: data)
        let detail = convertNextMoe(work, vndbID: vnID)
        saveVisualNovelCache(detail, key: key)
        return detail
    }

    func convertNextMoe(
        _ work: NextMoe作品,
        vndbID: String
    ) -> 视觉小说详细信息 {
        let titles = work.titles?.map { title in
            用户多语言标题(
                lang: title.lang,
                title: title.title,
                latin: title.latin,
                official: title.titleKind == "official",
                main: title.titleKind == "official"
            )
        } ?? []
        let mainTitle = work.displayName
        let aliases = titles
            .filter { $0.title != mainTitle }
            .map(\.title)
        let platforms = work.platforms?.map(\.platform) ?? []
        let rating = work.ratings?.first(where: { $0.source == "vndb" })
        let tags = work.tags?.compactMap { tag -> 视觉小说标签? in
            guard let id = tag.id else { return nil }
            return 视觉小说标签(
                id: id,
                name: tag.displayName,
                rating: 1,
                spoiler: nextMoeSpoilerLevel(tag.spoiler),
                lie: false,
                category: tag.isSexual ? "ero" : tag.tagKind
            )
        }
        let developers = work.companies?.filter {
            $0.attributionRole == "developer" || $0.attributionRole == "circle"
        }.map {
            视觉小说开发商(id: $0.id, name: $0.displayName, original: nil)
        }
        let screenshots = work.screenshots?.enumerated().map { index, screenshot in
            视觉小说截图(
                id: screenshot.hash.isEmpty ? String(index) : screenshot.hash,
                url: screenshot.url,
                thumbnail: screenshot.url,
                sexual: nextMoeRisk(screenshot.sexual),
                violence: nextMoeRisk(screenshot.violence)
            )
        }
        let relations = work.relations?.compactMap { relation -> 视觉小说相关? in
            guard let relatedID = nextMoeVNDBID(from: relation.work.refs) else { return nil }
            return 视觉小说相关(
                id: relatedID,
                title: relation.work.displayName,
                titles: nextMoeTitles(relation.work.titles),
                relation: relation.relationType,
                relation_official: true,
                image: nextMoeImage(relation.work.cover)
            )
        }
        let staff = work.credits?.flatMap { group in
            group.credits.map {
                视觉小说制作人员(
                    eid: nil,
                    role: group.roleKey,
                    note: nil,
                    id: $0.id,
                    name: $0.displayName,
                    original: $0.latin
                )
            }
        }
        let va = work.characters?.flatMap { character in
            character.voices.map { voice in
                视觉小说声优关系(
                    note: nil,
                    staff: 人员基础信息(
                        id: voice.id,
                        name: voice.displayName,
                        original: voice.latin
                    ),
                    character: 视觉小说声优关系.角色信息(
                        id: character.id,
                        name: character.displayName,
                        original: character.latin,
                        aliases: nil,
                        image: character.image.map {
                            角色图片(
                                url: $0.url,
                                dims: [$0.width ?? 0, $0.height ?? 0],
                                sexual: nextMoeRisk($0.sexual),
                                violence: nextMoeRisk($0.violence)
                            )
                        }
                    )
                )
            }
        }
        let links = work.links?.map {
            视觉小说外链(url: $0.url, label: $0.source, name: $0.source)
        }
        let description = nextMoeDescription(work.intros)
        return 视觉小说详细信息(
            id: vndbID,
            title: mainTitle,
            titles: titles,
            aliases: aliases,
            olang: work.olang,
            devstatus: work.releaseStatus == "released" ? 0 : 1,
            released: work.releaseDate,
            languages: [work.olang],
            platforms: platforms,
            image: nextMoeImage(work.cover),
            length: nil,
            length_minutes: nil,
            length_votes: nil,
            description: description,
            rating: rating?.score,
            votecount: rating?.voteCount,
            tags: tags,
            developers: developers,
            screenshots: screenshots,
            relations: relations,
            staff: staff,
            va: va,
            extlinks: links
        )
    }

    func fetchNextMoeVNReleases(
        vnID: String,
        forceRefresh: Bool
    ) async throws -> [视觉小说发行版本] {
        let key = "nextmoe_vn_releases_v1_\(vnID)"
        if !forceRefresh,
           let cached = releaseCacheEntry(for: key),
           isFresh(cached.savedAt, lifetime: releaseCacheLifetime) {
            return cached.value
        }
        let works = try await nextMoeList(query: [
            URLQueryItem(name: "refs", value: nextMoeVNDBReference(for: vnID)),
            URLQueryItem(name: "include", value: "refs"),
            URLQueryItem(name: "nsfw", value: "true")
        ])
        guard let work = works.items.first else {
            throw URLError(.resourceUnavailable)
        }
        var query = [URLQueryItem(name: "limit", value: "100")]
        query.append(URLQueryItem(name: "nsfw", value: "true"))
        let data = try await nextMoeRequest(
            path: "works/\(work.id)/releases",
            query: query
        )
        let list = try JSONDecoder().decode(
            NextMoe列表<NextMoe发行版本>.self,
            from: data
        )
        let releases = list.items.map { release in
            视觉小说发行版本(
                id: release.id,
                title: release.title ?? release.id,
                alttitle: nil,
                released: release.date,
                languages: release.lang.isEmpty ? nil : [
                    视觉小说发行语言(
                        lang: release.lang,
                        title: nil,
                        latin: nil,
                        mtl: nil,
                        main: true
                    )
                ],
                platforms: release.platforms.isEmpty
                    ? [release.platform]
                    : release.platforms,
                official: release.releaseKind == "default",
                visualNovels: [
                    视觉小说发行关联(id: vnID, releaseType: release.releaseKind)
                ]
            )
        }
        saveReleaseCache(releases, key: key)
        return releases
    }

    func fetchNextMoeCharacterDetail(
        characterID: String,
        forceRefresh: Bool
    ) async throws -> 角色详细信息 {
        let key = "nextmoe_character_detail_v1_\(characterID)"
        if !forceRefresh,
           let cached = characterCacheEntry(for: key),
           isFresh(cached.savedAt, lifetime: 缓存策略.当前.characterDetailLifetime) {
            return cached.value
        }
        let normalizedID = characterID.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let catalogID: String
        if normalizedID.hasPrefix("c") {
            let lookup: NextMoe列表<NextMoe角色> = try await nextMoeList(
                path: "characters",
                query: [
                    URLQueryItem(
                        name: "refs",
                        value: nextMoeCharacterReference(for: normalizedID)
                    ),
                    URLQueryItem(name: "include", value: "refs"),
                    URLQueryItem(name: "nsfw", value: "true")
                ]
            )
            guard let resolvedID = lookup.items.first?.id else {
                throw URLError(.resourceUnavailable)
            }
            catalogID = resolvedID
        } else {
            guard !normalizedID.isEmpty else {
                throw URLError(.resourceUnavailable)
            }
            catalogID = normalizedID
        }

        let data = try await nextMoeRequest(
            path: "characters/\(catalogID)",
            query: [
                URLQueryItem(name: "view", value: "full"),
                URLQueryItem(name: "include", value: "image,aliases,intros,traits,refs"),
                URLQueryItem(name: "nsfw", value: "true")
            ]
        )
        let character = try JSONDecoder().decode(NextMoe角色.self, from: data)
        let appearances: [NextMoe出演]
        if let appearancesData = try? await nextMoeRequest(
            path: "characters/\(catalogID)/appearances",
            query: [
                URLQueryItem(name: "limit", value: "100"),
                URLQueryItem(name: "nsfw", value: "true")
            ]
        ),
           let decoded = try? JSONDecoder().decode(
               NextMoe列表<NextMoe出演>.self,
               from: appearancesData
           ) {
            appearances = decoded.items
        } else {
            appearances = []
        }

        let value = convertNextMoeCharacter(
            character,
            vndbID: nextMoeCharacterVNDBID(from: character.refs) ?? characterID,
            appearances: appearances
        )
        saveCharacterCache(value, key: key)
        return value
    }

    func convertNextMoeCharacter(
        _ character: NextMoe角色,
        vndbID: String,
        appearances: [NextMoe出演]
    ) -> 角色详细信息 {
        let description = nextMoeDescription(character.intros)
        let traits = character.traits?.map {
            角色特征(
                id: $0.id,
                name: $0.displayName,
                group_name: $0.group ?? "",
                spoiler: nextMoeSpoilerLevel($0.spoiler),
                lie: $0.isLie,
                sexual: $0.isSexual
            )
        }
        let birthday = character.birthday.flatMap { value -> [Int]? in
            let parts = value.split(separator: "-").compactMap { Int($0) }
            return parts.count == 2 ? [parts[0], parts[1]] : nil
        }
        let vns = appearances.compactMap { appearance -> 角色视觉小说关系? in
            guard let vnID = nextMoeVNDBID(from: appearance.work.refs) else {
                return nil
            }
            return 角色视觉小说关系(
                id: vnID,
                title: appearance.work.displayName,
                titles: nextMoeTitles(appearance.work.titles),
                image: nextMoeImage(appearance.work.cover),
                spoiler: nextMoeSpoilerLevel(appearance.spoiler),
                role: appearance.rosterRole
            )
        }
        return 角色详细信息(
            id: vndbID,
            name: character.displayName,
            original: character.latin,
            aliases: character.aliases?.map(\.value),
            description: description,
            image: character.image.map {
                角色图片(
                    url: $0.url,
                    dims: [$0.width ?? 0, $0.height ?? 0],
                    sexual: nextMoeRisk($0.sexual),
                    violence: nextMoeRisk($0.violence)
                )
            },
            blood_type: character.bloodType,
            height: character.heightCM,
            weight: character.weightKG,
            bust: character.measurements?.bustCM,
            waist: character.measurements?.waistCM,
            hips: character.measurements?.hipCM,
            cup: character.measurements?.cup,
            age: nil,
            birthday: birthday,
            sex: character.gender.map { [$0] },
            gender: character.gender.map { [$0] },
            vns: vns,
            traits: traits
        )
    }

    func nextMoeTitles(_ titles: [NextMoe标题]?) -> [用户多语言标题]? {
        titles?.map {
            用户多语言标题(
                lang: $0.lang,
                title: $0.title,
                latin: $0.latin,
                official: $0.titleKind == "official",
                main: $0.titleKind == "official"
            )
        }
    }

    func nextMoeImage(_ image: NextMoe图片?) -> 视觉小说图片? {
        guard let image else { return nil }
        return 视觉小说图片(
            id: nil,
            url: image.url,
            thumbnail: image.url,
            sexual: nextMoeRisk(image.sexual),
            violence: nextMoeRisk(image.violence),
            dims: [image.width ?? 0, image.height ?? 0]
        )
    }

    func nextMoeVNDBID(from refs: [NextMoeRef]?) -> String? {
        guard let reference = refs?.first(where: { $0.source == "vndb" }) else {
            return nil
        }
        let externalID = reference.externalID
        return externalID.hasPrefix("v") ? externalID : "v\(externalID)"
    }

    func nextMoeCharacterVNDBID(from refs: [NextMoeRef]?) -> String? {
        guard let reference = refs?.first(where: { $0.source == "vndb" }) else {
            return nil
        }
        let externalID = reference.externalID
        return externalID.hasPrefix("c") ? externalID : "c\(externalID)"
    }

    func nextMoeDescription(_ intros: [NextMoeIntro]?) -> String? {
        let preferred = ["zh-Hans", "zh", "ja", "en"]
        return preferred.compactMap { lang in
            intros?.first(where: { $0.lang == lang })?.value
        }.first ?? intros?.first?.value
    }

    func nextMoeSpoilerLevel(_ value: String) -> Int {
        switch value {
        case "major": return 2
        case "minor": return 1
        default: return 0
        }
    }

    func nextMoeRisk(_ value: String?) -> Double? {
        switch value {
        case "explicit", "brutal": return 2
        case "suggestive", "violent": return 1
        case "safe", "tame": return 0
        default: return nil
        }
    }

    func fetchCharacterDetail(
        characterID: String,
        forceRefresh: Bool = false
    ) async throws -> 角色详细信息 {
        if NextMoe内容设置.已启用 {
            do {
                return try await fetchNextMoeCharacterDetail(
                    characterID: characterID,
                    forceRefresh: forceRefresh
                )
            } catch {
                try Task.checkCancellation()
            }
        }
        let cacheKey = characterCacheKey(characterID)
        if !forceRefresh,
           let cached = characterCacheEntry(for: cacheKey),
           isFresh(
               cached.savedAt,
               lifetime: 缓存策略.当前.characterDetailLifetime
           ) {
            return cached.value
        }

        let url = URL(string: "\(baseURL)/character")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        if forceRefresh {
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let fields = """
        name,original,aliases,description,image{url,dims,sexual,violence},\
        blood_type,height,weight,bust,waist,hips,cup,age,birthday,sex,gender,\
        vns{spoiler,role,id,title,titles{lang,title,latin,official,main},image{id,url,thumbnail,sexual,violence,dims}},\
        traits{id,name,group_name,spoiler,lie,sexual}
        """
        request.httpBody = try JSONSerialization.data(
            withJSONObject: [
                "filters": ["id", "=", characterID],
                "fields": fields,
                "results": 1
            ]
        )

        struct 角色响应: Codable {
            let results: [角色详细信息]
        }

        let data = try await perform(request, accepting: [200])
        guard let character = try JSONDecoder()
            .decode(角色响应.self, from: data)
            .results
            .first else {
            throw URLError(.resourceUnavailable)
        }
        saveCharacterCache(character, key: cacheKey)
        return character
    }

    func loadCachedCharacterDetail(
        characterID: String
    ) -> 角色详细信息? {
        characterCacheEntry(
            for: characterCacheKey(characterID)
        )?.value
    }

    struct Token权限信息: Decodable {
        let permissions: [String]
    }

}
