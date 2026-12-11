import CryptoKit
import Foundation

@MainActor
extension VNDB服务 {
    func 搜索视觉小说(
        关键词: String,
        筛选: 视觉小说搜索筛选,
        排序: 视觉小说搜索排序,
        降序: Bool,
        页码: Int,
        每页: Int
    ) async throws -> 搜索分页响应<视觉小说搜索结果> {
        let query = 关键词.trimmingCharacters(in: .whitespacesAndNewlines)
        let fields = """
        title,alttitle,titles{lang,title,latin,official,main},aliases,released,\
        languages,platforms,image{id,url,thumbnail,dims,sexual,violence},\
        length,length_minutes,rating,votecount,\
        tags{category},developers{id,name,original}
        """
        let filterObject: Any = query.isEmpty && 筛选.isEmpty
            ? []
            : 作品筛选条件(keyword: query, filters: 筛选)
        let effectiveSort = query.isEmpty && 排序 == .relevance
            ? 视觉小说搜索排序.rating
            : 排序
        let effectiveDescending = query.isEmpty && 排序 == .relevance
            ? effectiveSort.defaultIsDescending
            : 降序
        let pageSize = min(max(每页, 1), 100)
        func 请求(_ filters: Any, page: Int) async throws -> 搜索分页响应<视觉小说搜索结果> {
            let body: [String: Any] = [
                "filters": filters,
                "fields": fields,
                "sort": effectiveSort.apiSort,
                "reverse": effectiveDescending,
                "results": pageSize,
                "page": max(page, 1),
                "count": false
            ]
            let data = try await 执行搜索请求(
                endpoint: "vn",
                body: body,
                cacheKey: "vn_search_\(搜索缓存键(query: query, body: body))"
            )
            return try JSONDecoder().decode(搜索分页响应<视觉小说搜索结果>.self, from: data)
        }

        guard effectiveSort == .released else {
            return try await 请求(filterObject, page: 页码)
        }
        // 按发行日期排序时，VNDB 会把未定（TBA）排在最前面（降序时）。分两段：先翻完有日期的，再接着翻 TBA
        let 有日期 = 搜索条件组合(filterObject, with: ["released", "<=", "2099-12-31"] as [Any])
        let 未定 = 搜索条件组合(filterObject, with: ["released", ">", "2099-12-31"] as [Any])
        let datedPages = try await 视觉小说页数(有日期, 每页: pageSize, query: query)
        if 页码 <= datedPages {
            let response = try await 请求(有日期, page: 页码)
            // 有日期的最后一页之后还有 TBA，由下一页接着读
            return 搜索分页响应(results: response.results, more: true)
        }
        return try await 请求(未定, page: 页码 - datedPages)
    }

    /// 符合条件的作品一共几页（只读数量，结果跟着搜索缓存一起缓存）。
    func 视觉小说页数(_ filters: Any, 每页: Int, query: String) async throws -> Int {
        struct 数量: Decodable { let count: Int? }
        let body: [String: Any] = ["filters": filters, "results": 0, "count": true]
        let data = try await 执行搜索请求(
            endpoint: "vn",
            body: body,
            cacheKey: "vn_search_count_\(搜索缓存键(query: query, body: body))"
        )
        let count = (try JSONDecoder().decode(数量.self, from: data).count) ?? 0
        return (count + 每页 - 1) / 每页
    }

    func 获取搜索筛选目录(
        forceRefresh: Bool = false
    ) async throws -> VNDB搜索筛选目录 {
        let cached = 搜索筛选目录缓存()
        if !forceRefresh,
           let cached,
           isFresh(cached.savedAt, lifetime: schemaCacheLifetime) {
            return VNDB搜索筛选目录.builtIn.merging(
                Self.规范化搜索筛选目录(cached.value)
            )
        }

        do {
            guard let url = URL(string: "\(baseURL)/schema") else {
                throw URLError(.badURL)
            }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            let data = try await perform(request, accepting: [200])
            let catalog = try Self.解析搜索筛选目录(data)
            let merged = VNDB搜索筛选目录.builtIn.merging(catalog)
            let entry = 缓存条目(savedAt: Date(), value: merged)
            schemaMemoryCache = entry
            saveDiskCache(entry, key: "vndb_schema_filter_catalog")
            return merged
        } catch {
            if let cached {
                return VNDB搜索筛选目录.builtIn.merging(
                    Self.规范化搜索筛选目录(cached.value)
                )
            }
            throw error
        }
    }

    nonisolated static func 解析搜索筛选目录(
        _ data: Data
    ) throws -> VNDB搜索筛选目录 {
        guard let root = try JSONSerialization.jsonObject(with: data)
            as? [String: Any] else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: [], debugDescription: "Invalid VNDB schema")
            )
        }

        let enumerations = root["enums"] as? [String: Any] ?? root
        let languages = schemaOptions(
            from: enumerations,
            keys: ["language", "languages"]
        ) + schemaObjectOptions(
            from: root["languages"]
        )
        let platforms = schemaOptions(
            from: enumerations,
            keys: ["platform", "platforms"]
        ) + schemaObjectOptions(
            from: root["platforms"]
        )
        guard !platforms.isEmpty else {
            throw DecodingError.dataCorrupted(
                .init(
                    codingPath: [],
                    debugDescription: "Missing platform enumeration"
                )
            )
        }
        return VNDB搜索筛选目录(
            languages: deduplicatedSchemaOptions(
                languages,
                normalizeLanguageCodes: true
            ),
            platforms: deduplicatedSchemaOptions(platforms)
        )
    }

    nonisolated static func 规范化搜索筛选目录(
        _ catalog: VNDB搜索筛选目录
    ) -> VNDB搜索筛选目录 {
        VNDB搜索筛选目录(
            languages: deduplicatedSchemaOptions(
                catalog.languages,
                normalizeLanguageCodes: true
            ),
            platforms: deduplicatedSchemaOptions(catalog.platforms)
        )
    }

    nonisolated static func schemaObjectOptions(
        from raw: Any?
    ) -> [VNDB筛选选项] {
        guard let values = raw as? [String: Any] else { return [] }
        return values.map { code, value in
            let name: String
            if let value = value as? String {
                name = value
            } else if let value = value as? [String: Any] {
                name = value["name"] as? String
                    ?? value["label"] as? String
                    ?? value["title"] as? String
                    ?? code
            } else {
                name = code
            }
            return .init(code: code, name: name)
        }
    }

    nonisolated static func deduplicatedSchemaOptions(
        _ options: [VNDB筛选选项],
        normalizeLanguageCodes: Bool = false
    ) -> [VNDB筛选选项] {
        var seen: Set<String> = []
        return options
            .compactMap { option in
                let code = normalizeLanguageCodes
                    ? normalizedVNDBLanguageCode(option.code)
                    : option.code
                guard !code.isEmpty, seen.insert(code).inserted else { return nil }
                return VNDB筛选选项(code: code, name: option.name)
            }
            .sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    nonisolated static func schemaOptions(
        from enumerations: [String: Any],
        keys: [String]
    ) -> [VNDB筛选选项] {
        guard let raw = keys.compactMap({ enumerations[$0] }).first else {
            return []
        }

        var options: [VNDB筛选选项] = []
        if let values = raw as? [String: Any] {
            for (code, value) in values {
                let name: String
                if let value = value as? String {
                    name = value
                } else if let value = value as? [String: Any] {
                    name = value["name"] as? String
                        ?? value["label"] as? String
                        ?? value["title"] as? String
                        ?? code
                } else {
                    name = code
                }
                options.append(.init(code: code, name: name))
            }
        } else if let values = raw as? [Any] {
            for value in values {
                if let code = value as? String {
                    options.append(.init(code: code, name: code))
                    continue
                }
                guard let value = value as? [String: Any],
                      let code = value["code"] as? String
                        ?? value["id"] as? String
                        ?? value["value"] as? String else {
                    continue
                }
                let name = value["name"] as? String
                    ?? value["label"] as? String
                    ?? value["title"] as? String
                    ?? code
                options.append(.init(code: code, name: name))
            }
        }

        var seen: Set<String> = []
        return options
            .filter { !$0.code.isEmpty && seen.insert($0.code).inserted }
            .sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    func 搜索角色(
        关键词: String,
        页码: Int,
        每页: Int
    ) async throws -> 搜索分页响应<角色搜索结果> {
        let query = 关键词.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw VNDB服务错误.无效搜索关键词 }

        let body: [String: Any] = [
            "filters": ["search", "=", query],
            "fields": "name,original,aliases,image{url,sexual,violence},vns{id,role}",
            "sort": "searchrank",
            "reverse": false,
            "results": min(max(每页, 1), 100),
            "page": max(页码, 1),
            "count": false
        ]

        let data = try await 执行搜索请求(endpoint: "character", body: body)
        return try JSONDecoder().decode(
            搜索分页响应<角色搜索结果>.self,
            from: data
        )
    }

    /// 按编号批量获取视觉小说，字段与搜索结果相同，按传入顺序返回。
    func 按编号获取视觉小说(_ ids: [String]) async throws -> [视觉小说搜索结果] {
        guard !ids.isEmpty else { return [] }
        let fields = """
        title,alttitle,titles{lang,title,latin,official,main},aliases,released,\
        languages,platforms,image{id,url,thumbnail,dims,sexual,violence},\
        length,length_minutes,rating,votecount,\
        tags{category},developers{id,name,original}
        """
        let body: [String: Any] = [
            "filters": 编号筛选(ids),
            "fields": fields,
            "results": min(ids.count, 100),
        ]
        let data = try await 执行搜索请求(
            endpoint: "vn",
            body: body,
            cacheKey: "vn_search_\(搜索缓存键(query: "", body: body))"
        )
        let results = try JSONDecoder().decode(
            搜索分页响应<视觉小说搜索结果>.self,
            from: data
        ).results
        return 按编号排序(results, ids: ids, id: \.id)
    }

    struct 视觉小说系列节点: Codable {
        struct 关系: Codable {
            let id: String
            let relation: String
            let relation_official: Bool?
        }
        let id: String
        let title: String
        let titles: [用户多语言标题]?
        let released: String?
        let image: 视觉小说图片?
        let relations: [关系]?
    }

    /// 按编号批量获取视觉小说和它们的关系，用来找出同一系列的作品（见 `系列补全`）。
    func 按编号获取系列关系(_ ids: [String]) async throws -> [视觉小说系列节点] {
        guard !ids.isEmpty else { return [] }
        let body: [String: Any] = [
            "filters": 编号筛选(ids),
            "fields": "title,titles{lang,title,latin,official,main},released,image{url,thumbnail,sexual,violence},relations{id,relation,relation_official}",
            "results": min(ids.count, 100),
        ]
        let data = try await 执行搜索请求(
            endpoint: "vn",
            body: body,
            cacheKey: "vn_search_series_\(搜索缓存键(query: "", body: body))"
        )
        return try JSONDecoder().decode(搜索分页响应<视觉小说系列节点>.self, from: data).results
    }

    /// 按编号批量获取角色，字段与搜索结果相同，按传入顺序返回。
    func 按编号获取角色(_ ids: [String]) async throws -> [角色搜索结果] {
        guard !ids.isEmpty else { return [] }
        let body: [String: Any] = [
            "filters": 编号筛选(ids),
            "fields": "name,original,aliases,image{url,sexual,violence},vns{id,role}",
            "results": min(ids.count, 100),
        ]
        let data = try await 执行搜索请求(
            endpoint: "character",
            body: body,
            cacheKey: "character_search_\(搜索缓存键(query: "", body: body))"
        )
        let results = try JSONDecoder().decode(
            搜索分页响应<角色搜索结果>.self,
            from: data
        ).results
        return 按编号排序(results, ids: ids, id: \.id)
    }

    /// 按编号批量获取并同时满足筛选条件，按传入顺序返回。设备端智能搜索找到、但 VNDB 搜索没返回的条目
    /// 用它补上详情；带上筛选条件，筛选在综合搜索里对这些条目同样生效。
    func 按编号获取视觉小说(_ ids: [String], 筛选: 视觉小说搜索筛选) async throws -> [视觉小说搜索结果] {
        guard !筛选.isEmpty else { return try await 按编号获取视觉小说(ids) }
        guard !ids.isEmpty else { return [] }
        let fields = """
        title,alttitle,titles{lang,title,latin,official,main},aliases,released,\
        languages,platforms,image{id,url,thumbnail,dims,sexual,violence},\
        length,length_minutes,rating,votecount,\
        tags{category},developers{id,name,original}
        """
        let body: [String: Any] = [
            "filters": 搜索条件组合(编号筛选(ids), with: 作品筛选条件(keyword: "", filters: 筛选)),
            "fields": fields,
            "results": min(ids.count, 100),
        ]
        let data = try await 执行搜索请求(
            endpoint: "vn",
            body: body,
            cacheKey: "vn_search_\(搜索缓存键(query: "", body: body))"
        )
        let results = try JSONDecoder().decode(搜索分页响应<视觉小说搜索结果>.self, from: data).results
        return 按编号排序(results, ids: ids, id: \.id)
    }

    func 按编号获取角色(_ ids: [String], 筛选: 搜索扩展筛选) async throws -> [角色搜索结果] {
        try await 按编号获取扩展对象(
            endpoint: "character",
            ids: ids,
            fields: "name,original,aliases,image{url,sexual,violence},vns{id,role}",
            筛选: 扩展筛选条件(筛选, scope: .character)
        )
    }

    func 按编号获取制作人员(_ ids: [String], 筛选: 搜索扩展筛选) async throws -> [探索制作人员] {
        try await 按编号获取扩展对象(
            endpoint: "staff",
            ids: ids,
            fields: VNDB服务.searchStaffFields,
            筛选: 搜索条件组合(["ismain", "=", 1], with: 扩展筛选条件(筛选, scope: .staff))
        )
    }

    func 按编号获取会社(_ ids: [String], 筛选: 搜索扩展筛选) async throws -> [探索会社] {
        try await 按编号获取扩展对象(
            endpoint: "producer",
            ids: ids,
            fields: VNDB服务.searchProducerFields,
            筛选: 扩展筛选条件(筛选, scope: .producer)
        )
    }

    func 按编号获取扩展对象<Item: Codable & Identifiable>(
        endpoint: String,
        ids: [String],
        fields: String,
        筛选: Any
    ) async throws -> [Item] where Item.ID == String {
        guard !ids.isEmpty else { return [] }
        let body: [String: Any] = [
            "filters": 搜索条件组合(编号筛选(ids), with: 筛选),
            "fields": fields,
            "results": min(ids.count, 100),
        ]
        let data = try await 执行搜索请求(
            endpoint: endpoint,
            body: body,
            cacheKey: "\(endpoint)_ids_\(搜索缓存键(query: "", body: body))"
        )
        let results = try JSONDecoder().decode(搜索分页响应<Item>.self, from: data).results
        return 按编号排序(results, ids: ids, id: \.id)
    }

    /// 作品筛选条件；发行版本规则编成嵌套的 release 筛选（作品至少有一个发行版本满足）。
    func 作品筛选条件(keyword: String, filters: 视觉小说搜索筛选) -> Any {
        let 作品条件 = VNDB视觉小说筛选编译器.filterObject(keyword: keyword, filters: filters)
        let 发行版本条件 = 扩展筛选条件(filters.发行版本规则, scope: .release)
        if let 空 = 发行版本条件 as? [Any], 空.isEmpty {
            return 作品条件
        }
        return 搜索条件组合(作品条件, with: ["release", "=", 发行版本条件])
    }

    func 编号筛选(_ ids: [String]) -> [Any] {
        ids.count == 1
            ? ["id", "=", ids[0]]
            : ["or"] + ids.map { ["id", "=", $0] as [Any] }
    }

    func 按编号排序<Item>(
        _ items: [Item],
        ids: [String],
        id: KeyPath<Item, String>
    ) -> [Item] {
        let order = Dictionary(
            ids.enumerated().map { ($1, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return items.sorted {
            (order[$0[keyPath: id]] ?? .max) < (order[$1[keyPath: id]] ?? .max)
        }
    }

    func 搜索角色(
        关键词: String,
        筛选: 搜索扩展筛选,
        排序: 搜索扩展排序,
        降序: Bool,
        页码: Int,
        每页: Int
    ) async throws -> 搜索分页响应<角色搜索结果> {
        let body = 搜索扩展请求体(
            endpoint: "character",
            keyword: 关键词,
            filter: 扩展筛选条件(筛选, scope: .character),
            fields: "name,original,aliases,image{url,sexual,violence},vns{id,role}",
            sort: 排序.apiSort(for: .character),
            reverse: 降序,
            page: 页码,
            pageSize: 每页
        )
        let data = try await 执行搜索请求(
            endpoint: "character", body: body,
            cacheKey: "character_search_\(搜索缓存键(query: 关键词, body: body))"
        )
        return try JSONDecoder().decode(搜索分页响应<角色搜索结果>.self, from: data)
    }

    func 搜索发行版本(
        关键词: String,
        页码: Int,
        每页: Int
    ) async throws -> 搜索分页响应<探索发行版本> {
        try await 搜索扩展对象(
            endpoint: "release",
            关键词: 关键词,
            fields: VNDB服务.searchReleaseFields,
            页码: 页码,
            每页: 每页
        )
    }

    func 搜索发行版本(
        关键词: String,
        筛选: 搜索扩展筛选,
        排序: 搜索扩展排序,
        降序: Bool,
        页码: Int,
        每页: Int
    ) async throws -> 搜索分页响应<探索发行版本> {
        try await 搜索扩展对象(
            endpoint: "release",
            关键词: 关键词,
            fields: VNDB服务.searchReleaseFields,
            附加筛选: 扩展筛选条件(筛选, scope: .release),
            排序: 排序.apiSort(for: .release),
            降序: 降序,
            页码: 页码,
            每页: 每页,
            允许空关键词: true
        )
    }

    func 搜索制作人员(
        关键词: String,
        页码: Int,
        每页: Int
    ) async throws -> 搜索分页响应<探索制作人员> {
        try await 搜索扩展对象(
            endpoint: "staff",
            关键词: 关键词,
            fields: VNDB服务.searchStaffFields,
            附加筛选: ["ismain", "=", 1],
            页码: 页码,
            每页: 每页
        )
    }

    func 搜索制作人员(
        关键词: String,
        筛选: 搜索扩展筛选,
        排序: 搜索扩展排序,
        降序: Bool,
        页码: Int,
        每页: Int
    ) async throws -> 搜索分页响应<探索制作人员> {
        try await 搜索扩展对象(
            endpoint: "staff",
            关键词: 关键词,
            fields: VNDB服务.searchStaffFields,
            附加筛选: 搜索条件组合(
                ["ismain", "=", 1],
                with: 扩展筛选条件(筛选, scope: .staff)
            ),
            排序: 排序.apiSort(for: .staff),
            降序: 降序,
            页码: 页码,
            每页: 每页,
            允许空关键词: true
        )
    }

    func 搜索会社(
        关键词: String,
        页码: Int,
        每页: Int
    ) async throws -> 搜索分页响应<探索会社> {
        try await 搜索扩展对象(
            endpoint: "producer",
            关键词: 关键词,
            fields: VNDB服务.searchProducerFields,
            页码: 页码,
            每页: 每页
        )
    }

    func 搜索会社(
        关键词: String,
        筛选: 搜索扩展筛选,
        排序: 搜索扩展排序,
        降序: Bool,
        页码: Int,
        每页: Int
    ) async throws -> 搜索分页响应<探索会社> {
        try await 搜索扩展对象(
            endpoint: "producer",
            关键词: 关键词,
            fields: VNDB服务.searchProducerFields,
            附加筛选: 扩展筛选条件(筛选, scope: .producer),
            排序: 排序.apiSort(for: .producer),
            降序: 降序,
            页码: 页码,
            每页: 每页,
            允许空关键词: true
        )
    }

    func 扩展筛选条件(
        _ filters: 搜索扩展筛选,
        scope: 搜索范围
    ) -> Any {
        let expressions = filters.configuredRules.compactMap {
            扩展规则表达式($0, scope: scope)
        }
        switch expressions.count {
        case 0: return []
        case 1: return expressions[0]
        default:
            var result: [Any] = ["and"]
            result.append(contentsOf: expressions)
            return result
        }
    }

    func 扩展规则表达式(
        _ rule: 搜索扩展筛选规则组,
        scope: 搜索范围
    ) -> [Any]? {
        let expressions = rule.configuredConditions.compactMap {
            扩展条件表达式($0, scope: scope, mode: rule.matchMode)
        }
        guard !expressions.isEmpty else { return nil }

        var expression: [Any]
        if expressions.count == 1 {
            expression = expressions[0]
        } else {
            expression = ["and"]
            expression.append(contentsOf: expressions)
        }
        return rule.isExcluded ? 反转扩展表达式(expression) : expression
    }

    func 扩展条件表达式(
        _ condition: 搜索扩展筛选条件,
        scope: 搜索范围,
        mode: 视觉小说筛选匹配方式
    ) -> [Any]? {
        guard 扩展字段适用(condition.field, scope: scope) else { return nil }
        let leaves: [[Any]] = condition.normalizedStringValues.compactMap { value in
            switch condition.field {
            case .birthday:
                guard let month = Int(value), (1...12).contains(month) else {
                    return nil
                }
                return ["birthday", "=", [month, 0]]
            case .role:
                let allowedValues: Set<String>
                switch scope {
                case .character:
                    allowedValues = ["main", "primary", "side", "appears"]
                case .staff:
                    allowedValues = [
                        "scenario", "director", "chardesign", "art", "music",
                        "songs", "translator", "editor", "qa", "staff"
                    ]
                default:
                    return nil
                }
                guard allowedValues.contains(value) else { return nil }
                return ["role", "=", value]
            case .trait:
                return ["trait", "=", value]
            case .releaseTime:
                switch value {
                case "recent": return ["released", "<=", "today"]
                case "upcoming":
                    return [
                        "and",
                        ["released", ">", "today"],
                        ["released", "!=", "TBA"]
                    ]
                default: return nil
                }
            case .releaseAttribute:
                switch value {
                case "freeware": return ["freeware", "=", 1]
                case "official": return ["official", "=", 1]
                default: return nil
                }
            case .language:
                return ["lang", "=", value]
            case .platform:
                return ["platform", "=", value]
            case .type:
                return ["type", "=", value]
            }
        }
        guard !leaves.isEmpty else { return nil }
        if leaves.count == 1 { return leaves[0] }
        var expression: [Any] = [mode == .all ? "and" : "or"]
        expression.append(contentsOf: leaves)
        return expression
    }

    func 扩展字段适用(
        _ field: 搜索扩展筛选字段,
        scope: 搜索范围
    ) -> Bool {
        switch (scope, field) {
        case (.character, .birthday), (.character, .role), (.character, .trait): return true
        case (.release, .releaseTime), (.release, .releaseAttribute),
             (.release, .language), (.release, .platform): return true
        case (.staff, .role): return true
        case (.producer, .type): return true
        default: return false
        }
    }

    func 反转扩展表达式(_ expression: [Any]) -> [Any] {
        guard let operatorName = expression.first as? String else { return expression }
        if operatorName == "and" || operatorName == "or" {
            let invertedOperator = operatorName == "and" ? "or" : "and"
            var result: [Any] = [invertedOperator]
            result.append(contentsOf: expression.dropFirst().map { value in
                if let value = value as? [Any] {
                    return 反转扩展表达式(value) as Any
                }
                return value
            })
            return result
        }
        guard expression.count == 3,
              let comparison = expression[1] as? String else {
            return expression
        }
        let inverted: String
        switch comparison {
        case "=": inverted = "!="
        case "!=": inverted = "="
        case ">=": inverted = "<"
        case ">": inverted = "<="
        case "<=": inverted = ">"
        case "<": inverted = ">="
        default: inverted = comparison
        }
        return [expression[0], inverted, expression[2]]
    }

    func 搜索扩展请求体(
        endpoint: String,
        keyword: String,
        filter: Any,
        fields: String,
        sort: String,
        reverse: Bool,
        page: Int,
        pageSize: Int
    ) -> [String: Any] {
        var filters: Any = filter
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            filters = 搜索条件组合(filter, with: ["search", "=", query])
        }
        let effectiveSort = query.isEmpty && sort == "searchrank" ? "id" : sort
        let effectiveReverse = query.isEmpty && sort == "searchrank" ? true : reverse
        return [
            "filters": filters,
            "fields": fields,
            "sort": effectiveSort,
            "reverse": effectiveReverse,
            "results": min(max(pageSize, 1), 100),
            "page": max(page, 1),
            "count": false
        ]
    }

    func 搜索条件组合(_ lhs: Any, with rhs: Any) -> [Any] {
        if let lhs = lhs as? [Any], lhs.isEmpty {
            return rhs as? [Any] ?? [rhs]
        }
        if let rhs = rhs as? [Any], rhs.isEmpty {
            return lhs as? [Any] ?? [lhs]
        }
        return ["and", lhs, rhs]
    }

    func 搜索扩展对象<Item: Codable>(
        endpoint: String,
        关键词: String,
        fields: String,
        附加筛选: Any? = nil,
        排序: String = "searchrank",
        降序: Bool = false,
        页码: Int,
        每页: Int,
        允许空关键词: Bool = false
    ) async throws -> 搜索分页响应<Item> {
        let query = 关键词.trimmingCharacters(in: .whitespacesAndNewlines)
        guard 允许空关键词 || !query.isEmpty else {
            throw VNDB服务错误.无效搜索关键词
        }

        let searchFilter: Any? = query.isEmpty ? nil : ["search", "=", query]
        let filters: Any = if let 附加筛选, let searchFilter {
            搜索条件组合(searchFilter, with: 附加筛选)
        } else if let searchFilter {
            searchFilter
        } else if let 附加筛选 {
            附加筛选
        } else {
            []
        }
        let effectiveSort = query.isEmpty && 排序 == "searchrank" ? "id" : 排序
        let effectiveDescending = query.isEmpty && 排序 == "searchrank"
            ? true
            : 降序
        let body: [String: Any] = [
            "filters": filters,
            "fields": fields,
            "sort": effectiveSort,
            "reverse": effectiveDescending,
            "results": min(max(每页, 1), 100),
            "page": max(页码, 1),
            "count": false
        ]
        let data = try await 执行搜索请求(
            endpoint: endpoint,
            body: body,
            cacheKey: "\(endpoint)_search_\(搜索缓存键(query: query, body: body))"
        )
        return try JSONDecoder().decode(
            搜索分页响应<Item>.self,
            from: data
        )
    }

    func 执行搜索请求(
        endpoint: String,
        body: [String: Any],
        cacheKey: String? = nil
    ) async throws -> Data {
        scheduleExpiredSearchCacheRemoval()
        if let cacheKey,
           searchCacheLifetime > 0,
           let cached: 缓存条目<Data> = loadDiskCache(key: cacheKey),
           isFresh(cached.savedAt, lifetime: searchCacheLifetime) {
            return cached.value
        }
        guard let url = URL(string: "\(baseURL)/\(endpoint)") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data = try await perform(request, accepting: [200])
        if let cacheKey, searchCacheLifetime > 0 {
            saveDiskCache(
                缓存条目(savedAt: Date(), value: data),
                key: cacheKey
            )
        }
        return data
    }

    func scheduleExpiredSearchCacheRemoval() {
        let now = Date()
        if let lastSearchCacheCleanupAt,
           now.timeIntervalSince(lastSearchCacheCleanupAt) < 5 * 60 {
            return
        }
        lastSearchCacheCleanupAt = now

        let directory = cacheDirectory
        let lifetime = searchCacheLifetime
        Task.detached(priority: .utility) {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else {
                return
            }

            for file in files {
                let name = file.deletingPathExtension().lastPathComponent
                guard name.contains("_search_") else { continue }
                if lifetime == 0 {
                    try? FileManager.default.removeItem(at: file)
                    continue
                }
                guard let values = try? file.resourceValues(
                    forKeys: [.contentModificationDateKey]
                ),
                let modifiedAt = values.contentModificationDate,
                now.timeIntervalSince(modifiedAt) > lifetime else {
                    continue
                }
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    func 搜索缓存键(query: String, body: [String: Any]) -> String {
        let bodyData = (try? JSONSerialization.data(
            withJSONObject: body,
            options: [.sortedKeys]
        )) ?? Data()
        let digest = SHA256.hash(data: Data(query.utf8) + bodyData)
            .map { String(format: "%02x", $0) }
            .joined()
        return digest
    }

}
