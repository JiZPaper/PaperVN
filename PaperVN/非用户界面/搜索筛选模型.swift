import Foundation
import SwiftUI

nonisolated func 搜索发行年份显示文本(_ year: Int) -> String {
    String(
        format: String(localized: "%lld年"),
        Int64(year)
    )
}

func developmentStatusTitle(_ status: Int) -> String {
    switch status {
    case 0: return String(localized: "已完结")
    case 1: return String(localized: "开发中")
    default: return String(localized: "已取消")
    }
}

enum 视觉小说筛选匹配方式: String, CaseIterable, Codable, Hashable, Identifiable {
    case all
    case any

    var id: Self { self }

    var localizedTitle: String {
        switch self {
        case .all: return String(localized: "满足所有条件")
        case .any: return String(localized: "满足任一条件")
        }
    }

    var localizedShortTitle: String {
        switch self {
        case .all: return String(localized: "所有")
        case .any: return String(localized: "任一")
        }
    }
}

enum 视觉小说筛选字段: String, CaseIterable, Codable, Hashable, Identifiable {
    case language
    case platform
    case length
    case rating
    case developmentStatus
    case tag
    case releaseYear

    static let availableFields: [Self] = [
        .language,
        .platform,
        .length,
        .rating,
        .developmentStatus,
        .tag,
        .releaseYear
    ]

    var id: Self { self }

    var localizedTitle: String {
        switch self {
        case .language: return String(localized: "语言")
        case .platform: return String(localized: "平台")
        case .length: return String(localized: "篇幅")
        case .rating: return String(localized: "评分")
        case .developmentStatus: return String(localized: "开发状态")
        case .tag: return String(localized: "标签")
        case .releaseYear: return String(localized: "发行时间")
        }
    }

    var systemImage: String {
        switch self {
        case .language: return "character.bubble"
        case .platform: return "rectangle.3.group"
        case .length: return "clock"
        case .rating: return "chart.bar.xaxis"
        case .developmentStatus: return "hammer"
        case .tag: return "tag"
        case .releaseYear: return "calendar"
        }
    }
}

struct 视觉小说筛选条件: Codable, Hashable, Identifiable {
    let id: UUID
    var field: 视觉小说筛选字段
    var stringValues: Set<String>
    var integerValues: Set<Int>
    var minimumRating: Int?
    var maximumRating: Int?

    init(
        id: UUID = UUID(),
        field: 视觉小说筛选字段,
        stringValues: Set<String> = [],
        integerValues: Set<Int> = [],
        minimumRating: Int? = nil,
        maximumRating: Int? = nil
    ) {
        self.id = id
        self.field = field
        self.stringValues = stringValues
        self.integerValues = integerValues
        self.minimumRating = minimumRating
        self.maximumRating = maximumRating
    }

    nonisolated var isConfigured: Bool {
        switch field {
        case .language, .platform, .tag:
            return !normalizedStringValues.isEmpty
        case .length, .developmentStatus, .releaseYear:
            return !normalizedIntegerValues.isEmpty
        case .rating:
            return normalizedMinimumRating != nil || normalizedMaximumRating != nil
        }
    }

    nonisolated var normalizedStringValues: [String] {
        Set(
            stringValues.compactMap { value in
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }
        ).sorted()
    }

    nonisolated var normalizedIntegerValues: [Int] {
        let allowedRange: ClosedRange<Int>
        switch field {
        case .length: allowedRange = 1...5
        case .developmentStatus: allowedRange = 0...2
        case .releaseYear: allowedRange = 1980...2100
        default: return integerValues.sorted()
        }
        return integerValues.filter(allowedRange.contains).sorted()
    }

    nonisolated var normalizedMinimumRating: Int? {
        minimumRating.map { min(max($0, 10), 100) }
    }

    nonisolated var normalizedMaximumRating: Int? {
        maximumRating.map { min(max($0, 10), 100) }
    }
}

struct 视觉小说筛选规则组: Codable, Hashable, Identifiable {
    let id: UUID
    var matchMode: 视觉小说筛选匹配方式
    var isExcluded: Bool
    var conditions: [视觉小说筛选条件]

    init(
        id: UUID = UUID(),
        matchMode: 视觉小说筛选匹配方式 = .all,
        isExcluded: Bool = false,
        conditions: [视觉小说筛选条件] = []
    ) {
        self.id = id
        self.matchMode = matchMode
        self.isExcluded = isExcluded
        self.conditions = conditions
    }

    nonisolated var configuredConditions: [视觉小说筛选条件] {
        conditions.filter(\.isConfigured)
    }

    nonisolated var isConfigured: Bool {
        !configuredConditions.isEmpty
    }
}

struct 视觉小说搜索筛选: Codable, Hashable {
    var rules: [视觉小说筛选规则组]
    /// 对作品的发行版本的筛选：作品至少有一个发行版本满足这些条件。
    /// 综合搜索里发行版本收在作品下面，发行版本的筛选通过作品生效。
    var 发行版本规则 = 搜索扩展筛选()

    init(
        rules: [视觉小说筛选规则组] = [],
        languages: Set<String> = [],
        platforms: Set<String> = [],
        lengths: Set<Int> = [],
        minimumRating: Int? = nil,
        maximumRating: Int? = nil,
        developmentStatuses: Set<Int> = []
    ) {
        self.rules = rules

        if !languages.isEmpty {
            self.rules.append(
                视觉小说筛选规则组(
                    matchMode: .any,
                    conditions: [
                        视觉小说筛选条件(
                            field: .language,
                            stringValues: languages
                        )
                    ]
                )
            )
        }
        if !platforms.isEmpty {
            self.rules.append(
                视觉小说筛选规则组(
                    matchMode: .any,
                    conditions: [
                        视觉小说筛选条件(
                            field: .platform,
                            stringValues: platforms
                        )
                    ]
                )
            )
        }
        if !lengths.isEmpty {
            self.rules.append(
                视觉小说筛选规则组(
                    matchMode: .any,
                    conditions: [
                        视觉小说筛选条件(
                            field: .length,
                            integerValues: lengths
                        )
                    ]
                )
            )
        }
        if minimumRating != nil || maximumRating != nil {
            self.rules.append(
                视觉小说筛选规则组(
                    conditions: [
                        视觉小说筛选条件(
                            field: .rating,
                            minimumRating: minimumRating,
                            maximumRating: maximumRating
                        )
                    ]
                )
            )
        }
        if !developmentStatuses.isEmpty {
            self.rules.append(
                视觉小说筛选规则组(
                    matchMode: .any,
                    conditions: [
                        视觉小说筛选条件(
                            field: .developmentStatus,
                            integerValues: developmentStatuses
                        )
                    ]
                )
            )
        }
    }

    nonisolated var configuredRules: [视觉小说筛选规则组] {
        rules.filter(\.isConfigured)
    }

    nonisolated var isEmpty: Bool {
        configuredRules.isEmpty && 发行版本规则.isEmpty
    }

    nonisolated var activeFilterCount: Int {
        configuredRules.reduce(0) { count, rule in
            count + rule.configuredConditions.count
        }
    }
}

struct VNDB筛选选项: Codable, Hashable, Identifiable {
    let code: String
    let name: String

    var id: String { code }
}

struct VNDB搜索筛选目录: Codable, Hashable {
    var languages: [VNDB筛选选项]
    var platforms: [VNDB筛选选项]
    var tags: [VNDB筛选选项]
    var traits: [VNDB筛选选项]

    nonisolated init(
        languages: [VNDB筛选选项],
        platforms: [VNDB筛选选项],
        tags: [VNDB筛选选项] = [],
        traits: [VNDB筛选选项] = []
    ) {
        self.languages = languages
        self.platforms = platforms
        self.tags = tags
        self.traits = traits
    }

    private enum CodingKeys: String, CodingKey {
        case languages, platforms, tags, traits
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        languages = try container.decodeIfPresent([VNDB筛选选项].self, forKey: .languages) ?? []
        platforms = try container.decodeIfPresent([VNDB筛选选项].self, forKey: .platforms) ?? []
        tags = try container.decodeIfPresent([VNDB筛选选项].self, forKey: .tags) ?? []
        traits = try container.decodeIfPresent([VNDB筛选选项].self, forKey: .traits) ?? []
    }

    static let builtIn = VNDB搜索筛选目录(
        languages: [
            .init(code: "ja", name: "Japanese"),
            .init(code: "zh-Hans", name: "Simplified Chinese"),
            .init(code: "zh-Hant", name: "Traditional Chinese"),
            .init(code: "en", name: "English"),
            .init(code: "ko", name: "Korean"),
            .init(code: "ar", name: "Arabic"),
            .init(code: "bg", name: "Bulgarian"),
            .init(code: "ca", name: "Catalan"),
            .init(code: "cs", name: "Czech"),
            .init(code: "da", name: "Danish"),
            .init(code: "de", name: "German"),
            .init(code: "el", name: "Greek"),
            .init(code: "eo", name: "Esperanto"),
            .init(code: "es", name: "Spanish"),
            .init(code: "eu", name: "Basque"),
            .init(code: "fa", name: "Persian"),
            .init(code: "fi", name: "Finnish"),
            .init(code: "fr", name: "French"),
            .init(code: "ga", name: "Irish"),
            .init(code: "he", name: "Hebrew"),
            .init(code: "hi", name: "Hindi"),
            .init(code: "hr", name: "Croatian"),
            .init(code: "hu", name: "Hungarian"),
            .init(code: "id", name: "Indonesian"),
            .init(code: "it", name: "Italian"),
            .init(code: "lt", name: "Lithuanian"),
            .init(code: "lv", name: "Latvian"),
            .init(code: "ms", name: "Malay"),
            .init(code: "nl", name: "Dutch"),
            .init(code: "no", name: "Norwegian"),
            .init(code: "pl", name: "Polish"),
            .init(code: "pt-br", name: "Brazilian Portuguese"),
            .init(code: "pt-pt", name: "Portuguese"),
            .init(code: "ro", name: "Romanian"),
            .init(code: "ru", name: "Russian"),
            .init(code: "sk", name: "Slovak"),
            .init(code: "sl", name: "Slovenian"),
            .init(code: "sr", name: "Serbian"),
            .init(code: "sv", name: "Swedish"),
            .init(code: "ta", name: "Tamil"),
            .init(code: "th", name: "Thai"),
            .init(code: "tr", name: "Turkish"),
            .init(code: "uk", name: "Ukrainian"),
            .init(code: "ur", name: "Urdu"),
            .init(code: "vi", name: "Vietnamese")
        ],
        platforms: [
            .init(code: "win", name: "Windows"),
            .init(code: "mac", name: "macOS"),
            .init(code: "lin", name: "Linux"),
            .init(code: "ios", name: "iOS"),
            .init(code: "and", name: "Android"),
            .init(code: "web", name: "Web browser"),
            .init(code: "dos", name: "DOS"),
            .init(code: "switch", name: "Nintendo Switch"),
            .init(code: "ps5", name: "PlayStation 5"),
            .init(code: "ps4", name: "PlayStation 4"),
            .init(code: "ps3", name: "PlayStation 3"),
            .init(code: "ps2", name: "PlayStation 2"),
            .init(code: "ps1", name: "PlayStation"),
            .init(code: "psv", name: "PlayStation Vita"),
            .init(code: "psp", name: "PSP"),
            .init(code: "xboxx", name: "Xbox Series"),
            .init(code: "xone", name: "Xbox One"),
            .init(code: "x360", name: "Xbox 360"),
            .init(code: "n3ds", name: "Nintendo 3DS"),
            .init(code: "nds", name: "Nintendo DS"),
            .init(code: "wiiu", name: "Wii U"),
            .init(code: "wii", name: "Wii"),
            .init(code: "dc", name: "Dreamcast"),
            .init(code: "sat", name: "Sega Saturn"),
            .init(code: "sfc", name: "Super Nintendo"),
            .init(code: "nes", name: "Nintendo Entertainment System"),
            .init(code: "gba", name: "Game Boy Advance"),
            .init(code: "gbc", name: "Game Boy Color"),
            .init(code: "pce", name: "PC Engine"),
            .init(code: "pcfx", name: "PC-FX"),
            .init(code: "p98", name: "PC-98"),
            .init(code: "p88", name: "PC-88"),
            .init(code: "fmt", name: "FM Towns"),
            .init(code: "msx", name: "MSX"),
            .init(code: "x68", name: "Sharp X68000"),
            .init(code: "ws", name: "WonderSwan"),
            .init(code: "ngp", name: "Neo Geo Pocket"),
            .init(code: "dvd", name: "DVD Player"),
            .init(code: "bdp", name: "Blu-ray Player")
        ]
    )

    func merging(_ newer: VNDB搜索筛选目录) -> VNDB搜索筛选目录 {
        VNDB搜索筛选目录(
            languages: Self.merged(builtIn: languages, newer: newer.languages),
            platforms: Self.merged(builtIn: platforms, newer: newer.platforms),
            tags: Self.merged(builtIn: tags, newer: newer.tags),
            traits: Self.merged(builtIn: traits, newer: newer.traits)
        )
    }

    private static func merged(
        builtIn: [VNDB筛选选项],
        newer: [VNDB筛选选项]
    ) -> [VNDB筛选选项] {
        var values: [String: VNDB筛选选项] = [:]
        for option in builtIn where !option.code.isEmpty {
            values[option.code] = option
        }
        for option in newer where !option.code.isEmpty {
            values[option.code] = option
        }

        let preferredOrder = Dictionary(
            uniqueKeysWithValues: builtIn.enumerated().map { ($0.element.code, $0.offset) }
        )
        return values.values.sorted { lhs, rhs in
            let lhsOrder = preferredOrder[lhs.code]
            let rhsOrder = preferredOrder[rhs.code]
            switch (lhsOrder, rhsOrder) {
            case let (lhs?, rhs?): return lhs < rhs
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil):
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }
    }
}

private enum VNDB筛选值: Equatable {
    case string(String)
    case integer(Int)
    case array([VNDB筛选值])

    nonisolated var jsonObject: Any {
        switch self {
        case let .string(value): return value
        case let .integer(value): return value
        case let .array(values): return values.map(\.jsonObject)
        }
    }
}

private indirect enum VNDB筛选表达式: Equatable {
    case comparison(
        field: String,
        comparisonOperator: String,
        value: VNDB筛选值
    )
    case all([VNDB筛选表达式])
    case any([VNDB筛选表达式])

    nonisolated var jsonObject: Any {
        switch self {
        case let .comparison(field, comparisonOperator, value):
            return [field, comparisonOperator, value.jsonObject] as [Any]
        case let .all(expressions):
            var result: [Any] = ["and"]
            result.append(contentsOf: expressions.map(\.jsonObject))
            return result
        case let .any(expressions):
            var result: [Any] = ["or"]
            result.append(contentsOf: expressions.map(\.jsonObject))
            return result
        }
    }

    nonisolated var negated: VNDB筛选表达式 {
        switch self {
        case let .comparison(field, comparisonOperator, value):
            return .comparison(
                field: field,
                comparisonOperator: Self.inverted(comparisonOperator),
                value: value
            )
        case let .all(expressions):
            return .any(expressions.map(\.negated))
        case let .any(expressions):
            return .all(expressions.map(\.negated))
        }
    }

    nonisolated private static func inverted(_ comparisonOperator: String) -> String {
        switch comparisonOperator {
        case "=": return "!="
        case "!=": return "="
        case ">=": return "<"
        case ">": return "<="
        case "<=": return ">"
        case "<": return ">="
        default: return comparisonOperator
        }
    }
}

enum VNDB视觉小说筛选编译器 {
    nonisolated static func filterObject(
        keyword: String,
        filters: 视觉小说搜索筛选
    ) -> Any {
        let rules = filters.configuredRules.compactMap(ruleExpression)
        var expressions = rules
        if !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            expressions.insert(
                .comparison(
                    field: "search",
                    comparisonOperator: "=",
                    value: .string(keyword)
                ),
                at: 0
            )
        }

        guard let expression = combined(expressions, mode: .all) else {
            return ["id", ">=", "v1"] as [Any]
        }
        return expression.jsonObject
    }

    nonisolated private static func ruleExpression(
        _ rule: 视觉小说筛选规则组
    ) -> VNDB筛选表达式? {
        let configuredConditions = rule.configuredConditions
        let conditions = configuredConditions.compactMap { condition in
            conditionExpression(condition, groupMode: rule.matchMode)
        }
        guard let expression = combined(conditions, mode: .all) else {
            return nil
        }
        guard rule.isExcluded else { return expression }

        let negatedConditions: [VNDB筛选表达式] = configuredConditions.compactMap {
            condition -> VNDB筛选表达式? in
            guard let conditionExpression = conditionExpression(
                condition,
                groupMode: rule.matchMode
            ) else {
                return nil
            }
            guard condition.field == .rating else {
                return conditionExpression.negated
            }
            return combined(
                [
                    conditionExpression.negated,
                    .comparison(
                        field: "votecount",
                        comparisonOperator: "=",
                        value: .integer(0)
                    )
                ],
                mode: .any
            )
        }
        return combined(negatedConditions, mode: .any)
    }

    nonisolated private static func conditionExpression(
        _ condition: 视觉小说筛选条件,
        groupMode: 视觉小说筛选匹配方式
    ) -> VNDB筛选表达式? {
        switch condition.field {
        case .language:
            return equalityExpression(
                field: "lang",
                values: condition.normalizedStringValues.map(VNDB筛选值.string),
                mode: groupMode
            )
        case .platform:
            return equalityExpression(
                field: "platform",
                values: condition.normalizedStringValues.map(VNDB筛选值.string),
                mode: groupMode
            )
        case .tag:
            return equalityExpression(
                field: "tag",
                values: condition.normalizedStringValues.map(VNDB筛选值.string),
                mode: groupMode
            )
        case .length:
            return equalityExpression(
                field: "length",
                values: condition.normalizedIntegerValues.map(VNDB筛选值.integer),
                mode: .any
            )
        case .developmentStatus:
            return equalityExpression(
                field: "devstatus",
                values: condition.normalizedIntegerValues.map(VNDB筛选值.integer),
                mode: .any
            )
        case .rating:
            var bounds: [VNDB筛选表达式] = []
            if let minimum = condition.normalizedMinimumRating {
                bounds.append(
                    .comparison(
                        field: "rating",
                        comparisonOperator: ">=",
                        value: .integer(minimum)
                    )
                )
            }
            if let maximum = condition.normalizedMaximumRating {
                bounds.append(
                    .comparison(
                        field: "rating",
                        comparisonOperator: "<=",
                        value: .integer(maximum)
                    )
                )
            }
            return combined(bounds, mode: .all)
        case .releaseYear:
            let years = condition.normalizedIntegerValues.map { year in
                VNDB筛选表达式.all([
                    .comparison(field: "released", comparisonOperator: ">=", value: .string("\(year)-01-01")),
                    .comparison(field: "released", comparisonOperator: "<", value: .string("\(year + 1)-01-01"))
                ])
            }
            return combined(years, mode: groupMode)
        }
    }

    nonisolated private static func equalityExpression(
        field: String,
        values: [VNDB筛选值],
        mode: 视觉小说筛选匹配方式
    ) -> VNDB筛选表达式? {
        combined(
            values.map {
                .comparison(
                    field: field,
                    comparisonOperator: "=",
                    value: $0
                )
            },
            mode: mode
        )
    }

    nonisolated private static func combined(
        _ expressions: [VNDB筛选表达式],
        mode: 视觉小说筛选匹配方式
    ) -> VNDB筛选表达式? {
        let flattened = expressions.flatMap { expression in
            switch (mode, expression) {
            case let (.all, .all(children)):
                return children
            case let (.any, .any(children)):
                return children
            default:
                return [expression]
            }
        }

        switch flattened.count {
        case 0: return nil
        case 1: return flattened[0]
        default:
            return mode == .all ? .all(flattened) : .any(flattened)
        }
    }
}

struct 视觉小说筛选冲突: nonisolated Equatable {
    let ruleIndices: [Int]

    nonisolated init(ruleIndices: [Int]) {
        self.ruleIndices = ruleIndices
    }
}

enum VNDB筛选冲突检测器 {
    nonisolated static func conflict(
        in filters: 视觉小说搜索筛选
    ) -> 视觉小说筛选冲突? {
        var core = filters.rules.enumerated().compactMap { index, rule in
            rule.isConfigured ? 索引筛选规则(index: index, rule: rule) : nil
        }

        guard !isSatisfiable(core.map(\.rule)) else { return nil }

        var position = 0
        while position < core.count {
            var candidate = core
            candidate.remove(at: position)
            if !isSatisfiable(candidate.map(\.rule)) {
                core = candidate
            } else {
                position += 1
            }
        }

        return 视觉小说筛选冲突(ruleIndices: core.map(\.index))
    }

    nonisolated static func isSatisfiable(
        _ filters: 视觉小说搜索筛选
    ) -> Bool {
        isSatisfiable(filters.configuredRules)
    }

    nonisolated static func conflict(
        afterSetting condition: 视觉小说筛选条件,
        inRule ruleID: UUID,
        filters: 视觉小说搜索筛选
    ) -> 视觉小说筛选冲突? {
        var candidate = filters
        guard let ruleIndex = candidate.rules.firstIndex(where: {
            $0.id == ruleID
        }) else {
            return conflict(in: candidate)
        }

        if let conditionIndex = candidate.rules[ruleIndex].conditions
            .firstIndex(where: { $0.id == condition.id }) {
            candidate.rules[ruleIndex].conditions[conditionIndex] = condition
        } else {
            candidate.rules[ruleIndex].conditions.append(condition)
        }
        return conflict(in: candidate)
    }

    nonisolated static func conflict(
        afterSetting matchMode: 视觉小说筛选匹配方式,
        isExcluded: Bool,
        inRule ruleID: UUID,
        filters: 视觉小说搜索筛选
    ) -> 视觉小说筛选冲突? {
        var candidate = filters
        guard let ruleIndex = candidate.rules.firstIndex(where: {
            $0.id == ruleID
        }) else {
            return conflict(in: candidate)
        }

        candidate.rules[ruleIndex].matchMode = matchMode
        candidate.rules[ruleIndex].isExcluded = isExcluded
        return conflict(in: candidate)
    }

    nonisolated private static func isSatisfiable(
        _ rules: [视觉小说筛选规则组]
    ) -> Bool {
        let configuredRules = rules.filter(\.isConfigured)
        let variables = variables(in: configuredRules)
        var assignment: [筛选变量: 筛选变量值] = [:]
        return search(
            rules: configuredRules,
            variables: variables,
            assignment: &assignment
        )
    }

    nonisolated private static func search(
        rules: [视觉小说筛选规则组],
        variables: [筛选变量],
        assignment: inout [筛选变量: 筛选变量值]
    ) -> Bool {
        switch evaluate(rules: rules, assignment: assignment) {
        case .yes:
            return true
        case .no:
            return false
        case .unknown:
            break
        }

        guard let variable = variables.first(where: {
            assignment[$0] == nil
        }) else {
            return false
        }

        for value in domain(for: variable) {
            assignment[variable] = value
            if search(
                rules: rules,
                variables: variables,
                assignment: &assignment
            ) {
                assignment.removeValue(forKey: variable)
                return true
            }
        }
        assignment.removeValue(forKey: variable)
        return false
    }

    nonisolated private static func evaluate(
        rules: [视觉小说筛选规则组],
        assignment: [筛选变量: 筛选变量值]
    ) -> 部分真值 {
        部分真值.all(
            rules.map { rule in
                let match = 部分真值.all(
                    rule.configuredConditions.map { condition in
                        evaluate(
                            condition: condition,
                            matchMode: rule.matchMode,
                            assignment: assignment
                        )
                    }
                )
                return rule.isExcluded ? match.negated : match
            }
        )
    }

    nonisolated private static func evaluate(
        condition: 视觉小说筛选条件,
        matchMode: 视觉小说筛选匹配方式,
        assignment: [筛选变量: 筛选变量值]
    ) -> 部分真值 {
        switch condition.field {
        case .language:
            return evaluateMembership(
                condition.normalizedStringValues.map(筛选变量.language),
                matchMode: matchMode,
                assignment: assignment
            )
        case .platform:
            return evaluateMembership(
                condition.normalizedStringValues.map(筛选变量.platform),
                matchMode: matchMode,
                assignment: assignment
            )
        case .length:
            return evaluateInteger(
                variable: .length,
                allowedValues: Set(condition.normalizedIntegerValues),
                assignment: assignment
            )
        case .developmentStatus:
            return evaluateInteger(
                variable: .developmentStatus,
                allowedValues: Set(condition.normalizedIntegerValues),
                assignment: assignment
            )
        case .rating:
            guard let value = assignment[.rating] else { return .unknown }
            guard case let .integer(rating) = value else { return .no }
            if let minimum = condition.normalizedMinimumRating,
               rating < minimum {
                return .no
            }
            if let maximum = condition.normalizedMaximumRating,
               rating > maximum {
                return .no
            }
            return .yes
        case .tag, .releaseYear:
            return .yes
        }
    }

    nonisolated private static func evaluateMembership(
        _ variables: [筛选变量],
        matchMode: 视觉小说筛选匹配方式,
        assignment: [筛选变量: 筛选变量值]
    ) -> 部分真值 {
        let values: [部分真值] = variables.map { variable in
            guard let value = assignment[variable] else { return .unknown }
            return value == .flag(true) ? .yes : .no
        }
        return matchMode == .all
            ? 部分真值.all(values)
            : 部分真值.any(values)
    }

    nonisolated private static func evaluateInteger(
        variable: 筛选变量,
        allowedValues: Set<Int>,
        assignment: [筛选变量: 筛选变量值]
    ) -> 部分真值 {
        guard let value = assignment[variable] else { return .unknown }
        guard case let .integer(integer) = value else { return .no }
        return allowedValues.contains(integer) ? .yes : .no
    }

    nonisolated private static func variables(
        in rules: [视觉小说筛选规则组]
    ) -> [筛选变量] {
        var result: Set<筛选变量> = []
        for rule in rules {
            for condition in rule.configuredConditions {
                switch condition.field {
                case .language:
                    result.formUnion(
                        condition.normalizedStringValues.map(筛选变量.language)
                    )
                case .platform:
                    result.formUnion(
                        condition.normalizedStringValues.map(筛选变量.platform)
                    )
                case .length:
                    result.insert(.length)
                case .rating:
                    result.insert(.rating)
                case .developmentStatus:
                    result.insert(.developmentStatus)
                case .tag, .releaseYear:
                    break
                }
            }
        }
        return result.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.sortName < rhs.sortName
        }
    }

    nonisolated private static func domain(
        for variable: 筛选变量
    ) -> [筛选变量值] {
        switch variable {
        case .language, .platform:
            return [.flag(false), .flag(true)]
        case .developmentStatus:
            return (0...2).map(筛选变量值.integer)
        case .length:
            return [.unavailable] + (1...5).map(筛选变量值.integer)
        case .rating:
            return [.unavailable] + (10...100).map(筛选变量值.integer)
        }
    }
}

private struct 索引筛选规则 {
    let index: Int
    let rule: 视觉小说筛选规则组

    nonisolated init(index: Int, rule: 视觉小说筛选规则组) {
        self.index = index
        self.rule = rule
    }
}

private enum 筛选变量: nonisolated Hashable {
    case language(String)
    case platform(String)
    case length
    case rating
    case developmentStatus

    nonisolated var sortOrder: Int {
        switch self {
        case .language: return 0
        case .platform: return 1
        case .developmentStatus: return 2
        case .length: return 3
        case .rating: return 4
        }
    }

    nonisolated var sortName: String {
        switch self {
        case let .language(code), let .platform(code): return code
        case .length: return "length"
        case .rating: return "rating"
        case .developmentStatus: return "developmentStatus"
        }
    }
}

private enum 筛选变量值: nonisolated Equatable {
    case flag(Bool)
    case integer(Int)
    case unavailable
}

private enum 部分真值: nonisolated Equatable {
    case yes
    case no
    case unknown

    nonisolated var negated: 部分真值 {
        switch self {
        case .yes: return .no
        case .no: return .yes
        case .unknown: return .unknown
        }
    }

    nonisolated static func all(_ values: [部分真值]) -> 部分真值 {
        if values.contains(where: { $0 == .no }) { return .no }
        if values.contains(where: { $0 == .unknown }) { return .unknown }
        return .yes
    }

    nonisolated static func any(_ values: [部分真值]) -> 部分真值 {
        if values.contains(where: { $0 == .yes }) { return .yes }
        if values.contains(where: { $0 == .unknown }) { return .unknown }
        return .no
    }
}
