import Foundation
import SwiftUI

/// 当前语言的月份名称，例如“10月”“October”
private func 月份名称(_ month: Int) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = .current
    let symbols = calendar.standaloneMonthSymbols
    return symbols.indices.contains(month - 1) ? symbols[month - 1] : "\(month)"
}

private struct 筛选句子选项布局值: nonisolated LayoutValueKey {
    nonisolated static let defaultValue = false
}

/// 筛选规则句子的组成部分。句子以整句本地化模板给出，其中%1$@是显示方式菜单、%2$@是匹配方式菜单，
/// 拆分后各语言可以保留自己的语序。
private enum 筛选句子片段: Hashable {
    case 文本(String)
    case 显示方式
    case 匹配方式
    case 筛选对象

    static func 拆分(_ template: String) -> [筛选句子片段] {
        var result: [筛选句子片段] = []
        var remaining = Substring(template)
        while let range = remaining.range(of: #"%[123]\$@"#, options: .regularExpression) {
            appendText(remaining[..<range.lowerBound], to: &result)
            switch remaining[range] {
            case "%1$@": result.append(.显示方式)
            case "%2$@": result.append(.匹配方式)
            default: result.append(.筛选对象)
            }
            remaining = remaining[range.upperBound...]
        }
        appendText(remaining, to: &result)
        return result
    }

    /// 按词切分文本，让以空格分词的语言可以在词间换行
    private static func appendText(_ text: Substring, to result: inout [筛选句子片段]) {
        var token = ""
        for character in text {
            if !character.isWhitespace, token.last?.isWhitespace == true {
                result.append(.文本(token))
                token = ""
            }
            token.append(character)
        }
        if !token.isEmpty {
            result.append(.文本(token))
        }
    }
}

private struct 筛选句子布局: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        arrangement(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let result = arrangement(
            proposal: ProposedViewSize(width: bounds.width, height: nil),
            subviews: subviews
        )
        for index in subviews.indices {
            subviews[index].place(
                at: CGPoint(
                    x: bounds.minX + result.positions[index].x,
                    y: bounds.minY + result.positions[index].y
                ),
                proposal: ProposedViewSize(result.sizes[index])
            )
        }
    }

    private func arrangement(
        proposal: ProposedViewSize,
        subviews: Subviews
    ) -> (size: CGSize, positions: [CGPoint], sizes: [CGSize]) {
        let availableWidth = proposal.width ?? .infinity
        let dimensions = subviews.map {
            $0.dimensions(in: .unspecified)
        }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let referenceIndex = subviews.indices.first { index in
            let baseline = dimensions[index][.firstTextBaseline]
            return !subviews[index][筛选句子选项布局值.self]
                && baseline.isFinite
                && baseline > 0
                && baseline < sizes[index].height
        }
        let baselines = dimensions.enumerated().map { index, viewDimensions in
            let baseline = viewDimensions[.firstTextBaseline]
            if baseline.isFinite,
               baseline > 0,
               baseline < sizes[index].height {
                return baseline
            }
            if subviews[index][筛选句子选项布局值.self],
               let referenceIndex {
                let referenceBaseline = self.dimensionsBaseline(
                    dimensions: dimensions[referenceIndex],
                    fallbackHeight: sizes[referenceIndex].height
                )
                return (sizes[index].height - sizes[referenceIndex].height) / 2
                    + referenceBaseline
            }
            return sizes[index].height / 2
        }
        var positions = Array(repeating: CGPoint.zero, count: subviews.count)
        var lineIndices: [Int] = []
        var lineWidth: CGFloat = 0
        var lineAscent: CGFloat = 0
        var lineDescent: CGFloat = 0
        var maximumLineWidth: CGFloat = 0
        var y: CGFloat = 0

        func finishLine() {
            guard !lineIndices.isEmpty else { return }
            for index in lineIndices {
                positions[index].y = y + lineAscent - baselines[index]
            }
            maximumLineWidth = max(maximumLineWidth, lineWidth)
            y += lineAscent + lineDescent + verticalSpacing
            lineIndices.removeAll(keepingCapacity: true)
            lineWidth = 0
            lineAscent = 0
            lineDescent = 0
        }

        for index in subviews.indices {
            let size = sizes[index]
            let proposedX = lineIndices.isEmpty
                ? 0
                : lineWidth + horizontalSpacing
            if !lineIndices.isEmpty,
               proposedX + size.width > availableWidth {
                finishLine()
            }

            let x = lineIndices.isEmpty
                ? 0
                : lineWidth + horizontalSpacing
            positions[index].x = x
            lineIndices.append(index)
            lineWidth = x + size.width
            lineAscent = max(lineAscent, baselines[index])
            lineDescent = max(
                lineDescent,
                size.height - baselines[index]
            )
        }
        finishLine()

        let height = max(0, y - verticalSpacing)
        return (
            CGSize(
                width: proposal.width ?? maximumLineWidth,
                height: height
            ),
            positions,
            sizes
        )
    }

    private func dimensionsBaseline(
        dimensions: ViewDimensions,
        fallbackHeight: CGFloat
    ) -> CGFloat {
        let baseline = dimensions[.firstTextBaseline]
        return baseline.isFinite
            && baseline > 0
            && baseline < fallbackHeight
            ? baseline
            : fallbackHeight / 2
    }
}

private struct 篇幅筛选选项: Identifiable {
    let id: Int
    let title: String
    let duration: String

    static let all = [
        篇幅筛选选项(
            id: 1,
            title: String(localized: "超短篇"),
            duration: String(localized: "小于约2小时")
        ),
        篇幅筛选选项(
            id: 2,
            title: String(localized: "短篇"),
            duration: String(localized: "约2～10小时")
        ),
        篇幅筛选选项(
            id: 3,
            title: String(localized: "中篇"),
            duration: String(localized: "约10～30小时")
        ),
        篇幅筛选选项(
            id: 4,
            title: String(localized: "长篇"),
            duration: String(localized: "约30～50小时")
        ),
        篇幅筛选选项(
            id: 5,
            title: String(localized: "超长篇"),
            duration: String(localized: "大于约50小时")
        )
    ]
}

private struct 筛选条件编辑上下文: Identifiable {
    let ruleID: UUID
    let condition: 视觉小说筛选条件
    let isNew: Bool

    var id: UUID { condition.id }
}

private struct 搜索扩展筛选条件编辑上下文: Identifiable {
    var scope: 搜索范围 = .character
    let ruleID: UUID
    let condition: 搜索扩展筛选条件
    let isNew: Bool

    var id: UUID { condition.id }
}

private struct 筛选冲突提示: Identifiable {
    let id = UUID()
    let message: String
}

private func 筛选冲突说明(_ conflict: 视觉小说筛选冲突) -> String {
    let ruleNumbers = conflict.ruleIndices
        .map { String($0 + 1) }
    let localizedRuleNumbers = ListFormatter.localizedString(
        byJoining: ruleNumbers
    )
    let format = String(
        localized: "筛选条件%@中的设置互相冲突。请调整其中一项。"
    )
    return String.localizedStringWithFormat(format, localizedRuleNumbers)
}

private func 搜索筛选标签显示名称(_ option: VNDB筛选选项) -> String {
    let tag = 视觉小说标签(
        id: option.code,
        name: option.name,
        rating: 0,
        spoiler: 0,
        lie: nil,
        category: nil
    )
    return VNDB标签人工翻译.界面译文(for: tag) ?? option.name
}

/// 综合搜索的筛选：先选筛选对象（视觉小说、角色、发行版本、制作人员、开发与发行商），
/// 所有筛选条件都作用于这一种对象，筛选生效时搜索结果也只显示这一种对象。
/// 各对象的条件在页面内分别保留，切换对象不会丢失；完成时只保留所选对象的条件。
struct 综合搜索筛选页面: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var filters: 视觉小说搜索筛选
    @Binding var characterFilters: 搜索扩展筛选
    @Binding var staffFilters: 搜索扩展筛选
    @Binding var producerFilters: 搜索扩展筛选
    let onApply: () -> Void
    /// 只筛选一种对象（搜索的类别页、标签浏览）：不显示“筛选对象”
    let 固定对象: Bool

    @State private var 筛选对象: 搜索范围
    @State private var catalog = VNDB搜索筛选目录.builtIn
    @State private var editingCondition: 筛选条件编辑上下文?
    @State private var editingExtendedCondition: 搜索扩展筛选条件编辑上下文?
    @State private var conflictAlert: 筛选冲突提示?
    @State private var isLoadingTags = true
    @State private var isLoadingTraits = true

    init(
        visualNovelFilters: Binding<视觉小说搜索筛选>,
        characterFilters: Binding<搜索扩展筛选>,
        staffFilters: Binding<搜索扩展筛选>,
        producerFilters: Binding<搜索扩展筛选>,
        initialTarget: 搜索范围,
        固定对象: Bool = false,
        补充标签: [VNDB筛选选项] = [],
        补充特征: [VNDB筛选选项] = [],
        onApply: @escaping () -> Void
    ) {
        _filters = visualNovelFilters
        _characterFilters = characterFilters
        _staffFilters = staffFilters
        _producerFilters = producerFilters
        _筛选对象 = State(initialValue: initialTarget)
        self.固定对象 = 固定对象
        // 从详情页的标签进来时已经知道名称：目录里还没有（或载入的目录不含）这些标签、特征时也能显示名称而不是编号
        if !补充标签.isEmpty || !补充特征.isEmpty {
            _catalog = State(initialValue: VNDB搜索筛选目录.builtIn.merging(
                VNDB搜索筛选目录(languages: [], platforms: [], tags: 补充标签, traits: 补充特征)
            ))
        }
        self.onApply = onApply
    }

    private static let 扩展筛选对象: [搜索范围] = [.release, .character, .staff, .producer]

    private func 扩展筛选(_ scope: 搜索范围) -> Binding<搜索扩展筛选> {
        switch scope {
        case .release: return $filters.发行版本规则
        case .character: return $characterFilters
        case .staff: return $staffFilters
        case .producer: return $producerFilters
        case .visualNovel: return .constant(.init())
        }
    }

    private var 没有任何规则: Bool {
        filters.rules.isEmpty && Self.扩展筛选对象.allSatisfy { 扩展筛选($0).wrappedValue.rules.isEmpty }
    }

    var body: some View {
        let conflict = VNDB筛选冲突检测器.conflict(in: filters)

        平台滚动页面 {
            if !固定对象 {
            Section {
                Picker(selection: $筛选对象.animation()) {
                    ForEach(搜索范围.allCases) { scope in
                        Label(scope.localizedTitle, systemImage: scope.systemImage).tag(scope)
                    }
                } label: {
                    Text("筛选对象")
                }
                .pickerStyle(.automatic)
                .accessibilityIdentifier("search.filter.target")
            } footer: {
                Text(verbatim: String.localizedStringWithFormat(
                    String(localized: "搜索结果只包含符合条件的%@。"),
                    筛选对象.localizedTitle
                ))
            }
            }

            if 筛选对象 == .visualNovel {
                ForEach($filters.rules) { $rule in
                    ruleSection(rule: $rule, conflict: conflict)
                }
            } else {
                let scope = 筛选对象
                let rules = 扩展筛选(scope).wrappedValue.rules
                ForEach(Array(rules.enumerated()), id: \.element.id) { 序号, rule in
                    扩展筛选规则分区(
                        scope: scope,
                        rule: 扩展规则绑定(rule.id, scope: scope, fallback: rule),
                        序号: 序号 + 1,
                        catalog: catalog,
                        编辑条件: { condition, isNew in
                            editingExtendedCondition = 搜索扩展筛选条件编辑上下文(
                                scope: scope, ruleID: rule.id, condition: condition, isNew: isNew
                            )
                        },
                        删除规则: {
                            withAnimation {
                                扩展筛选(scope).wrappedValue.rules.removeAll { $0.id == rule.id }
                            }
                        }
                    )
                }
            }

            Section {
                addRuleButton
            } footer: {
                if 当前对象规则数 > 1 {
                    Text("需同时满足以上所有筛选条件。")
                }
            }
        }
        .平台分组列表样式()
        .navigationTitle("筛选")
        .平台柔和滚动边缘(for: .top)
        .平台内联导航标题()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Label("取消", systemImage: "xmark")
                }
            }

            ToolbarItem(placement: .平台主操作) {
                Menu {
                    Button(role: .destructive) {
                        withAnimation {
                            filters.rules.removeAll()
                            for scope in Self.扩展筛选对象 {
                                扩展筛选(scope).wrappedValue.rules.removeAll()
                            }
                        }
                    } label: {
                        Label("清除所有条件", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("更多")
                .disabled(没有任何规则)
            }

            ToolbarItem(placement: .confirmationAction) {
                Button {
                    applyFilters()
                } label: {
                    Label("完成", systemImage: "checkmark")
                }
                .液态玻璃醒目按钮(in: Circle())
            }
        }
        .sheet(item: $editingCondition) { context in
            NavigationStack {
                视觉小说筛选条件编辑页面(
                    initialCondition: context.condition,
                    catalog: $catalog,
                    isLoadingTags: $isLoadingTags,
                    validate: { condition in
                        VNDB筛选冲突检测器.conflict(
                            afterSetting: condition,
                            inRule: context.ruleID,
                            filters: filters
                        )
                    },
                    onSave: { condition in
                        saveCondition(
                            condition,
                            ruleID: context.ruleID,
                            isNew: context.isNew
                        )
                    }
                )
            }
            .平台近全屏弹窗(dragIndicator: .visible)
        }
        .sheet(item: $editingExtendedCondition) { context in
            NavigationStack {
                搜索扩展筛选条件编辑页面(
                    scope: context.scope,
                    initialCondition: context.condition,
                    catalog: $catalog,
                    isLoadingTraits: $isLoadingTraits,
                    onSave: { condition in
                        保存扩展条件(condition, context: context)
                    }
                )
            }
            .平台近全屏弹窗(dragIndicator: .visible)
        }
        .alert(item: $conflictAlert) { prompt in
            Alert(
                title: Text("筛选条件冲突"),
                message: Text(verbatim: prompt.message),
                dismissButton: .default(Text("好"))
            )
        }
        .task {
            await 载入目录()
        }
    }

    /// 有完整的标签、特征目录就直接用（过期了在后台刷新）；没有时先载入最常用的一页（一次请求），完整目录在后台下载，
    /// 下载期间条件页面里的搜索直接向 VNDB 搜索。以前每次打开都强制重新下载完整目录（三十多次请求、要一两分钟），
    /// 期间列表里只有从标签浏览带进来的那一个。
    private func 载入目录() async {
        let service = VNDB探索服务.shared
        let cachedTags = service.已缓存标签目录()
        let cachedTraits = service.已缓存特征目录()
        if let cachedTags { mergeTags(cachedTags) }
        if let cachedTraits { mergeTraits(cachedTraits) }
        isLoadingTags = cachedTags == nil
        isLoadingTraits = cachedTraits == nil

        // 先补上 VNDB 的语言、平台目录（内置的已经够用，只是补充）
        async let loadedCatalog = try? await VNDB服务.shared.获取搜索筛选目录()

        if cachedTags == nil, 筛选对象 == .visualNovel || !固定对象,
           let popular = try? await service.标签(来源: .popular, 页码: 1, 每页: 100, 强制刷新: false) {
            mergeTags(popular.results)
        }
        if cachedTraits == nil, 筛选对象 == .character || !固定对象,
           let popular = try? await service.特征(来源: .popular, 页码: 1, 每页: 100, 强制刷新: false) {
            mergeTraits(popular.results)
        }

        // 只筛选一种对象时只下载用得到的目录（两个目录一起下载要多等一倍）
        let 用标签 = 筛选对象 == .visualNovel || !固定对象
        let 用特征 = 筛选对象 == .character || !固定对象
        if !用标签 { isLoadingTags = false }
        if !用特征 { isLoadingTraits = false }
        // 先在主线程算好，async let 的初始化表达式不在主线程执行
        let 下载标签 = 用标签 && (cachedTags == nil || service.标签目录需要刷新())
        let 下载特征 = 用特征 && (cachedTraits == nil || service.特征目录需要刷新())
        let 刷新标签 = cachedTags != nil
        let 刷新特征 = cachedTraits != nil
        async let tagsDone: Void = 载入完整标签(需要: 下载标签, 刷新: 刷新标签)
        async let traitsDone: Void = 载入完整特征(需要: 下载特征, 刷新: 刷新特征)
        _ = await (tagsDone, traitsDone)
        if let baseCatalog = await loadedCatalog {
            catalog = catalog.merging(baseCatalog)
        }
    }

    private func 载入完整标签(需要: Bool, 刷新: Bool) async {
        guard 需要 else { return }
        if let tags = try? await VNDB探索服务.shared.所有标签(强制刷新: 刷新) { mergeTags(tags) }
        isLoadingTags = false
    }

    private func 载入完整特征(需要: Bool, 刷新: Bool) async {
        guard 需要 else { return }
        if let traits = try? await VNDB探索服务.shared.所有特征(强制刷新: 刷新) { mergeTraits(traits) }
        isLoadingTraits = false
    }
    private func mergeTraits(_ traits: [探索特征]) {
        let options = traits.map {
            VNDB筛选选项(code: $0.id, name: $0.name)
        }
        guard options != catalog.traits else { return }
        catalog = catalog.merging(
            VNDB搜索筛选目录(
                languages: [],
                platforms: [],
                traits: options
            )
        )
    }

    /// 按编号取条件组的绑定，条件组被删除后读取到的是删除前的值，不会越界。
    private func 扩展规则绑定(
        _ id: UUID,
        scope: 搜索范围,
        fallback: 搜索扩展筛选规则组
    ) -> Binding<搜索扩展筛选规则组> {
        let 筛选 = 扩展筛选(scope)
        return Binding(
            get: { 筛选.wrappedValue.rules.first { $0.id == id } ?? fallback },
            set: { newValue in
                guard let index = 筛选.wrappedValue.rules.firstIndex(where: { $0.id == id }) else { return }
                筛选.wrappedValue.rules[index] = newValue
            }
        )
    }

    private var 当前对象规则数: Int {
        筛选对象 == .visualNovel ? filters.rules.count : 扩展筛选(筛选对象).wrappedValue.rules.count
    }

    private func 保存扩展条件(_ condition: 搜索扩展筛选条件, context: 搜索扩展筛选条件编辑上下文) {
        let 筛选 = 扩展筛选(context.scope)
        guard let index = 筛选.wrappedValue.rules.firstIndex(where: { $0.id == context.ruleID }) else { return }
        if context.isNew {
            筛选.wrappedValue.rules[index].conditions.append(condition)
        } else if let conditionIndex = 筛选.wrappedValue.rules[index].conditions.firstIndex(where: { $0.id == condition.id }) {
            筛选.wrappedValue.rules[index].conditions[conditionIndex] = condition
        }
    }

    private func mergeTags(_ tags: [探索标签]) {
        let options = tags.map {
            VNDB筛选选项(code: $0.id, name: $0.name)
        }
        guard options != catalog.tags else { return }
        catalog = catalog.merging(
            VNDB搜索筛选目录(
                languages: [],
                platforms: [],
                tags: options
            )
        )
    }

    @ViewBuilder
    private func ruleSection(
        rule: Binding<视觉小说筛选规则组>,
        conflict: 视觉小说筛选冲突?
    ) -> some View {
        let ruleID = rule.wrappedValue.id
        let ruleIndex = filters.rules.firstIndex { $0.id == ruleID }
        let ruleNumber = (ruleIndex ?? 0) + 1
        let isConflicting = ruleIndex.map {
            conflict?.ruleIndices.contains($0) == true
        } ?? false

        Section {
            ruleSentence(for: rule)

            ForEach(rule.wrappedValue.conditions) { condition in
                conditionRow(condition) {
                    editingCondition = 筛选条件编辑上下文(
                        ruleID: ruleID,
                        condition: condition,
                        isNew: false
                    )
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        removeCondition(condition.id, from: ruleID)
                    } label: {
                        Label("删除筛选项", systemImage: "trash")
                    }
                }
            }

            addConditionMenu(for: rule.wrappedValue)
        } header: {
            HStack {
                Label {
                    Text(
                        verbatim: "\(String(localized: "筛选条件"))\(ruleNumber)"
                    )
                } icon: {
                    Image(
                        systemName: isConflicting
                            ? "exclamationmark.triangle.fill"
                            : "line.3.horizontal.decrease.circle"
                    )
                }
                .foregroundStyle(isConflicting ? .red : .secondary)
                Spacer()
                Button(role: .destructive) {
                    withAnimation {
                        filters.rules.removeAll { $0.id == ruleID }
                    }
                } label: {
                    Image(systemName: "trash")
                        .imageScale(.small)
                        .frame(width: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除筛选条件")
            }
            .textCase(nil)
        } footer: {
            if isConflicting {
                Text("此筛选条件中的设置互相冲突。")
                    .foregroundStyle(.red)
                    .textCase(nil)
            }
        }
    }

    private var addRuleButton: some View {
        Button {
            addRule()
        } label: {
            Label("添加筛选条件", systemImage: "plus")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("search.filter.addRule")
    }

    private func addConditionMenu(
        for rule: 视觉小说筛选规则组
    ) -> some View {
        Menu {
            ForEach(视觉小说筛选字段.availableFields) { field in
                Button {
                    editingCondition = 筛选条件编辑上下文(
                        ruleID: rule.id,
                        condition: 视觉小说筛选条件(field: field),
                        isNew: true
                    )
                } label: {
                    Label(
                        field.localizedTitle,
                        systemImage: field.systemImage
                    )
                }
                .disabled(rule.conditions.contains { $0.field == field })
            }
        } label: {
            Label("添加筛选项", systemImage: "plus")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("search.filter.rule.\(rule.id).addCondition")
    }

    private func conditionRow(
        _ condition: 视觉小说筛选条件,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: condition.field.systemImage)
                    .foregroundStyle(.tint)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: condition.field.localizedTitle)
                        .foregroundStyle(.primary)
                    Text(verbatim: conditionSummary(condition))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(
            "search.filter.condition.\(condition.field.rawValue)"
        )
    }

    private func addRule() {
        withAnimation {
            if 筛选对象 == .visualNovel {
                filters.rules.append(视觉小说筛选规则组())
            } else {
                扩展筛选(筛选对象).wrappedValue.rules.append(搜索扩展筛选规则组())
            }
        }
    }

    @ViewBuilder
    private func ruleSentence(
        for rule: Binding<视觉小说筛选规则组>
    ) -> some View {
        筛选句子布局(horizontalSpacing: 0, verticalSpacing: 6) {
            let parts = 筛选句子片段.拆分(String(localized: "%1$@满足以下%2$@条件的%3$@。"))
            ForEach(parts.indices, id: \.self) { index in
                switch parts[index] {
                case .文本(let text):
                    Text(verbatim: text)
                case .显示方式:
                    exclusionMenu(for: rule)
                case .匹配方式:
                    matchModeMenu(for: rule)
                case .筛选对象:
                    Text(verbatim: 搜索范围.visualNovel.localizedTitle)
                }
            }
        }
        .font(.body)
        .accessibilityIdentifier(
            "search.filter.rule.\(rule.wrappedValue.id).mode"
        )
    }

    private func exclusionMenu(
        for rule: Binding<视觉小说筛选规则组>
    ) -> some View {
        let title = rule.wrappedValue.isExcluded
            ? String(localized: "排除")
            : String(localized: "显示")

        return Menu {
            Picker("显示方式", selection: exclusionBinding(for: rule)) {
                Text("显示").tag(false)
                Text("排除").tag(true)
            }
        } label: {
            sentenceChoiceLabel(title)
        }
        .fixedSize()
        .layoutValue(key: 筛选句子选项布局值.self, value: true)
        .accessibilityLabel("显示方式")
        .accessibilityValue(Text(verbatim: title))
    }

    private func matchModeMenu(
        for rule: Binding<视觉小说筛选规则组>
    ) -> some View {
        let title = rule.wrappedValue.matchMode == .all
            ? String(localized: "所有")
            : String(localized: "任一")

        return Menu {
            Picker("匹配条件", selection: matchModeBinding(for: rule)) {
                Text("所有").tag(视觉小说筛选匹配方式.all)
                Text("任一").tag(视觉小说筛选匹配方式.any)
            }
        } label: {
            sentenceChoiceLabel(title)
        }
        .fixedSize()
        .layoutValue(key: 筛选句子选项布局值.self, value: true)
        .accessibilityLabel("匹配条件")
        .accessibilityValue(Text(verbatim: title))
    }

    private func sentenceChoiceLabel(_ title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(verbatim: title)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2)
        }
        .foregroundStyle(.tint)
    }

    private func exclusionBinding(
        for rule: Binding<视觉小说筛选规则组>
    ) -> Binding<Bool> {
        Binding(
            get: { rule.wrappedValue.isExcluded },
            set: { isExcluded in
                setRuleMode(
                    matchMode: rule.wrappedValue.matchMode,
                    isExcluded: isExcluded,
                    for: rule
                )
            }
        )
    }

    private func matchModeBinding(
        for rule: Binding<视觉小说筛选规则组>
    ) -> Binding<视觉小说筛选匹配方式> {
        Binding(
            get: { rule.wrappedValue.matchMode },
            set: { matchMode in
                setRuleMode(
                    matchMode: matchMode,
                    isExcluded: rule.wrappedValue.isExcluded,
                    for: rule
                )
            }
        )
    }

    private func setRuleMode(
        matchMode: 视觉小说筛选匹配方式,
        isExcluded: Bool,
        for rule: Binding<视觉小说筛选规则组>
    ) {
        guard matchMode != rule.wrappedValue.matchMode
            || isExcluded != rule.wrappedValue.isExcluded else { return }

        if let conflict = VNDB筛选冲突检测器.conflict(
            afterSetting: matchMode,
            isExcluded: isExcluded,
            inRule: rule.wrappedValue.id,
            filters: filters
        ) {
            showConflict(conflict)
            return
        }
        rule.wrappedValue.matchMode = matchMode
        rule.wrappedValue.isExcluded = isExcluded
    }

    private func saveCondition(
        _ condition: 视觉小说筛选条件,
        ruleID: UUID,
        isNew: Bool
    ) -> Bool {
        if let conflict = VNDB筛选冲突检测器.conflict(
            afterSetting: condition,
            inRule: ruleID,
            filters: filters
        ) {
            showConflict(conflict)
            return false
        }

        guard let ruleIndex = filters.rules.firstIndex(where: {
            $0.id == ruleID
        }) else {
            return false
        }

        if isNew {
            filters.rules[ruleIndex].conditions.append(condition)
        } else if let conditionIndex = filters.rules[ruleIndex].conditions
            .firstIndex(where: { $0.id == condition.id }) {
            filters.rules[ruleIndex].conditions[conditionIndex] = condition
        } else {
            return false
        }
        return true
    }

    /// 只保留所选对象的已设置条件，其他对象的条件全部清除。
    private func applyFilters() {
        var candidate = filters
        if 筛选对象 == .visualNovel {
            candidate.rules.removeAll { !$0.isConfigured }
            if let conflict = VNDB筛选冲突检测器.conflict(in: candidate) {
                showConflict(conflict)
                return
            }
        } else {
            candidate.rules.removeAll()
        }
        filters = candidate
        for scope in Self.扩展筛选对象 {
            if scope == 筛选对象 {
                扩展筛选(scope).wrappedValue.rules.removeAll { !$0.isConfigured }
            } else {
                扩展筛选(scope).wrappedValue.rules.removeAll()
            }
        }
        onApply()
        dismiss()
    }

    private func showConflict(_ conflict: 视觉小说筛选冲突) {
        conflictAlert = 筛选冲突提示(message: 筛选冲突说明(conflict))
    }

    private func removeCondition(_ conditionID: UUID, from ruleID: UUID) {
        guard let ruleIndex = filters.rules.firstIndex(where: {
            $0.id == ruleID
        }) else {
            return
        }
        withAnimation {
            filters.rules[ruleIndex].conditions.removeAll {
                $0.id == conditionID
            }
        }
    }

    private func conditionSummary(
        _ condition: 视觉小说筛选条件
    ) -> String {
        switch condition.field {
        case .language:
            return ListFormatter.localizedString(byJoining:
                condition.normalizedStringValues.map { code in
                    let fallback = catalog.languages.first {
                        $0.code == code
                    }?.name
                    return VNDB显示工具.语言名称(
                        code,
                        fallbackName: fallback
                    )
                }
            )
        case .platform:
            return ListFormatter.localizedString(byJoining:
                condition.normalizedStringValues.map { code in
                    let fallback = catalog.platforms.first {
                        $0.code == code
                    }?.name
                    return VNDB显示工具.平台名称(
                        code,
                        fallbackName: fallback
                    )
                }
            )
        case .length:
            return ListFormatter.localizedString(byJoining:
                condition.normalizedIntegerValues.compactMap { value in
                    篇幅筛选选项.all.first { $0.id == value }?.title
                }
            )
        case .rating:
            return ratingSummary(condition)
        case .developmentStatus:
            return ListFormatter.localizedString(
                byJoining: condition.normalizedIntegerValues
                    .map(developmentStatusTitle)
            )
        case .tag:
            return ListFormatter.localizedString(byJoining: condition.normalizedStringValues.map { code in
                guard let option = catalog.tags.first(where: { $0.code == code }) else {
                    return code
                }
                return 搜索筛选标签显示名称(option)
            })
        case .releaseYear:
            return ListFormatter.localizedString(byJoining: condition.normalizedIntegerValues.map { year in
                搜索发行年份显示文本(year)
            })
        }
    }

    private func ratingSummary(_ condition: 视觉小说筛选条件) -> String {
        let minimum = condition.normalizedMinimumRating
        let maximum = condition.normalizedMaximumRating
        switch (minimum, maximum) {
        case let (minimum?, maximum?):
            return String(
                format: "%.1f–%.1f",
                Double(minimum) / 10,
                Double(maximum) / 10
            )
        case let (minimum?, nil):
            let value = String(format: "%.1f", Double(minimum) / 10)
            return String(localized: "不低于\(value)")
        case let (nil, maximum?):
            let value = String(format: "%.1f", Double(maximum) / 10)
            return String(localized: "不高于\(value)")
        case (nil, nil):
            return String(localized: "未设置")
        }
    }
}

/// 筛选页里一个发行版本、角色、制作人员或会社条件组的分区。
private struct 扩展筛选规则分区: View {
    let scope: 搜索范围
    @Binding var rule: 搜索扩展筛选规则组
    let 序号: Int
    let catalog: VNDB搜索筛选目录
    let 编辑条件: (搜索扩展筛选条件, Bool) -> Void
    let 删除规则: () -> Void

    private var availableFields: [搜索扩展筛选字段] {
        搜索扩展筛选字段.available(for: scope)
    }

    var body: some View {
        Section {
            筛选句子布局(horizontalSpacing: 0, verticalSpacing: 6) {
                let parts = 筛选句子片段.拆分(String(localized: "%1$@满足以下%2$@条件的%3$@。"))
                ForEach(parts.indices, id: \.self) { partIndex in
                    switch parts[partIndex] {
                    case .文本(let text):
                        Text(verbatim: text)
                    case .显示方式:
                        Menu {
                            Picker("显示方式", selection: $rule.isExcluded) {
                                Text("显示").tag(false)
                                Text("排除").tag(true)
                            }
                        } label: {
                            sentenceChoiceLabel(
                                rule.isExcluded ? String(localized: "排除") : String(localized: "显示")
                            )
                        }
                    case .匹配方式:
                        Menu {
                            Picker("匹配条件", selection: $rule.matchMode) {
                                Text("所有").tag(视觉小说筛选匹配方式.all)
                                Text("任一").tag(视觉小说筛选匹配方式.any)
                            }
                        } label: {
                            sentenceChoiceLabel(rule.matchMode.localizedShortTitle)
                        }
                    case .筛选对象:
                        Text(verbatim: scope.localizedTitle)
                    }
                }
            }
            .font(.body)
            .accessibilityIdentifier("search.filter.rule.\(rule.id).mode")

            ForEach(rule.conditions) { condition in
                Button {
                    编辑条件(condition, false)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: condition.field.systemImage)
                            .foregroundStyle(.tint)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(condition.field.localizedTitle(for: scope))
                            Text(verbatim: summary(condition))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.filter.condition.\(condition.field.rawValue)")
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        withAnimation {
                            rule.conditions.removeAll { $0.id == condition.id }
                        }
                    } label: { Label("删除筛选项", systemImage: "trash") }
                }
            }

            Menu {
                ForEach(availableFields.filter { field in
                    !rule.conditions.contains { $0.field == field }
                }) { field in
                    Button {
                        编辑条件(搜索扩展筛选条件(field: field), true)
                    } label: { Label(field.localizedTitle(for: scope), systemImage: field.systemImage) }
                }
            } label: {
                Label("添加筛选项", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("search.filter.rule.\(rule.id).addCondition")
        } header: {
            HStack {
                Label {
                    Text(verbatim: "\(String(localized: "筛选条件"))\(序号)")
                } icon: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                Spacer()
                Button(role: .destructive) {
                    删除规则()
                } label: { Image(systemName: "trash") }
                .buttonStyle(.plain)
                .accessibilityLabel("删除筛选条件")
            }
            .textCase(nil)
        }
    }

    private func sentenceChoiceLabel(_ title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(verbatim: title)
            Image(systemName: "chevron.up.chevron.down").font(.caption2)
        }
        .foregroundStyle(.tint)
        .fixedSize()
        .layoutValue(key: 筛选句子选项布局值.self, value: true)
    }

    private func summary(_ condition: 搜索扩展筛选条件) -> String {
        condition.normalizedStringValues.map { value in
            switch condition.field {
            case .birthday: return Int(value).map(月份名称) ?? value
            case .language: return VNDB显示工具.语言名称(value)
            case .platform: return VNDB显示工具.平台名称(value)
            case .role:
                return roleTitle(value)
            case .trait:
                let source = catalog.traits.first { $0.code == value }?.name
                    ?? value
                return VNDB特征人工翻译.界面译文(source) ?? source
            case .releaseTime:
                return value == "recent" ? String(localized: "最近发行") : String(localized: "即将发行")
            case .releaseAttribute:
                return value == "freeware" ? String(localized: "免费版本") : String(localized: "官方版本")
            case .type:
                switch value {
                case "co": return String(localized: "会社")
                case "in": return String(localized: "个人")
                default: return String(localized: "同人制作组")
                }
            }
        }.reduce(into: "") { result, value in
            result = result.isEmpty ? value : ListFormatter.localizedString(byJoining: [result, value])
        }
    }

    private func roleTitle(_ value: String) -> String {
        switch value {
        case "main": return String(localized: "主角")
        case "primary": return String(localized: "主要角色")
        case "side": return String(localized: "次要角色")
        case "appears": return String(localized: "登场角色")
        case "scenario": return String(localized: "剧本")
        case "director": return String(localized: "导演")
        case "chardesign": return String(localized: "角色设计")
        case "art": return String(localized: "美术")
        case "music": return String(localized: "音乐")
        case "songs": return String(localized: "歌曲")
        case "translator": return String(localized: "翻译")
        case "editor": return String(localized: "编辑")
        case "qa": return String(localized: "质量保证")
        default: return String(localized: "其他人员")
        }
    }

}

private struct 搜索扩展筛选条件编辑页面: View {
    @Environment(\.dismiss) private var dismiss

    let scope: 搜索范围
    @Binding var catalog: VNDB搜索筛选目录
    @Binding var isLoadingTraits: Bool
    let onSave: (搜索扩展筛选条件) -> Void
    @State private var condition: 搜索扩展筛选条件
    @State private var searchText = ""
    /// 打开时已选的项目排在最前面（不随勾选移动）
    private let 初始已选: Set<String>

    init(
        scope: 搜索范围,
        initialCondition: 搜索扩展筛选条件,
        catalog: Binding<VNDB搜索筛选目录>,
        isLoadingTraits: Binding<Bool>,
        onSave: @escaping (搜索扩展筛选条件) -> Void
    ) {
        self.scope = scope
        _catalog = catalog
        _isLoadingTraits = isLoadingTraits
        self.onSave = onSave
        _condition = State(initialValue: initialCondition)
        初始已选 = initialCondition.stringValues
    }

    var body: some View {
        Group {
            if condition.field.requiresSearch {
                optionList
                    .searchable(
                        text: $searchText,
                        prompt: Text(verbatim: "搜索\(condition.field.localizedTitle(for: scope))")
                    )
                    .task(id: condition.field == .trait && isLoadingTraits ? searchText : "") { await 远程搜索特征() }
            } else {
                optionList
            }
        }
        .navigationTitle(Text(verbatim: condition.field.localizedTitle(for: scope)))
        .平台柔和滚动边缘(for: .top)
        .平台内联导航标题()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Label("取消", systemImage: "xmark") }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    guard condition.isConfigured else { return }
                    onSave(condition)
                    dismiss()
                } label: { Label("完成", systemImage: "checkmark") }
                .液态玻璃醒目按钮(in: Circle())
                .disabled(!condition.isConfigured)
            }
        }
    }

    private var optionList: some View {
        平台滚动页面 {
            if condition.field == .trait, isLoadingTraits, options.isEmpty, searchText.isEmpty {
                ForEach(0..<8, id: \.self) { index in
                    搜索筛选选项加载骨架行(index: index)
                }
            } else {
                ForEach(filteredOptions) { option in
                    Button {
                        condition.stringValues = toggled(option.code, in: condition.stringValues)
                    } label: {
                        HStack {
                            Text(verbatim: optionTitle(option))
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                                .opacity(condition.stringValues.contains(option.code) ? 1 : 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(condition.stringValues.contains(option.code) ? "已选择" : "未选择")
                    .accessibilityIdentifier("search.filter.\(condition.field.rawValue).\(option.code)")
                }
                if condition.field == .trait, isLoadingTraits {
                    搜索筛选目录加载中行(title: String(localized: "正在加载所有特征…"))
                }
            }
        }
        .平台分组列表样式()
    }

    private var options: [VNDB筛选选项] {
        switch condition.field {
        case .birthday:
            return (1...12).map { .init(code: "\($0)", name: 月份名称($0)) }
        case .role:
            if scope == .character {
                return [
                    .init(code: "main", name: String(localized: "主角")),
                    .init(code: "primary", name: String(localized: "主要角色")),
                    .init(code: "side", name: String(localized: "次要角色")),
                    .init(code: "appears", name: String(localized: "登场角色"))
                ]
            }
            return [
                .init(code: "scenario", name: String(localized: "剧本")),
                .init(code: "director", name: String(localized: "导演")),
                .init(code: "chardesign", name: String(localized: "角色设计")),
                .init(code: "art", name: String(localized: "美术")),
                .init(code: "music", name: String(localized: "音乐")),
                .init(code: "songs", name: String(localized: "歌曲")),
                .init(code: "translator", name: String(localized: "翻译")),
                .init(code: "editor", name: String(localized: "编辑")),
                .init(code: "qa", name: String(localized: "质量保证")),
                .init(code: "staff", name: String(localized: "其他人员"))
            ]
        case .trait:
            return catalog.traits
        case .releaseTime:
            return [
                .init(code: "recent", name: String(localized: "最近发行")),
                .init(code: "upcoming", name: String(localized: "即将发行"))
            ]
        case .releaseAttribute:
            return [
                .init(code: "freeware", name: String(localized: "免费版本")),
                .init(code: "official", name: String(localized: "官方版本"))
            ]
        case .language:
            return catalog.languages
        case .platform:
            return catalog.platforms
        case .type:
            return [
                .init(code: "co", name: String(localized: "会社")),
                .init(code: "in", name: String(localized: "个人")),
                .init(code: "ng", name: String(localized: "同人制作组"))
            ]
        }
    }

    private func 远程搜索特征() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard condition.field == .trait, isLoadingTraits, !query.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled,
              let traits = try? await VNDB探索服务.shared.搜索特征(query) else { return }
        catalog = catalog.merging(VNDB搜索筛选目录(
            languages: [], platforms: [], traits: traits.map { VNDB筛选选项(code: $0.id, name: $0.name) }
        ))
    }

    private var filteredOptions: [VNDB筛选选项] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            guard condition.field == .trait, !初始已选.isEmpty else { return options }
            return options.filter { 初始已选.contains($0.code) } + options.filter { !初始已选.contains($0.code) }
        }
        return options.filter {
            $0.code.localizedCaseInsensitiveContains(query)
                || optionTitle($0).localizedCaseInsensitiveContains(query)
        }
    }

    private func optionTitle(_ option: VNDB筛选选项) -> String {
        switch condition.field {
        case .language: return VNDB显示工具.语言名称(option.code, fallbackName: option.name)
        case .platform: return VNDB显示工具.平台名称(option.code, fallbackName: option.name)
        case .trait: return VNDB特征人工翻译.界面译文(option.name) ?? option.name
        default: return option.name
        }
    }

    private func toggled(_ value: String, in set: Set<String>) -> Set<String> {
        var result = set
        if result.contains(value) { result.remove(value) } else { result.insert(value) }
        return result
    }
}

private struct 视觉小说筛选条件编辑页面: View {
    @Environment(\.dismiss) private var dismiss

    @State private var condition: 视觉小说筛选条件
    @State private var searchText = ""
    /// 打开时已选的项目排在最前面（不随勾选移动，免得列表跳动）
    private let 初始已选: Set<String>

    @Binding var catalog: VNDB搜索筛选目录
    @Binding var isLoadingTags: Bool
    let validate: (视觉小说筛选条件) -> 视觉小说筛选冲突?
    let onSave: (视觉小说筛选条件) -> Bool

    init(
        initialCondition: 视觉小说筛选条件,
        catalog: Binding<VNDB搜索筛选目录>,
        isLoadingTags: Binding<Bool>,
        validate: @escaping (视觉小说筛选条件) -> 视觉小说筛选冲突?,
        onSave: @escaping (视觉小说筛选条件) -> Bool
    ) {
        _condition = State(initialValue: initialCondition)
        初始已选 = initialCondition.stringValues
        _catalog = catalog
        _isLoadingTags = isLoadingTags
        self.validate = validate
        self.onSave = onSave
    }

    var body: some View {
        let conflict = validate(condition)

        Group {
            switch condition.field {
            case .language:
                optionList(
                    filteredOptions(catalog.languages, field: .language),
                    field: .language
                )
                .searchable(text: $searchText, prompt: "搜索语言")
            case .platform:
                optionList(
                    filteredOptions(catalog.platforms, field: .platform),
                    field: .platform
                )
                .searchable(text: $searchText, prompt: "搜索平台")
            case .length:
                lengthList
            case .rating:
                ratingList
            case .developmentStatus:
                developmentStatusList
            case .tag:
                optionList(已选优先(filteredOptions(catalog.tags, field: .tag)), field: .tag)
                    .searchable(text: $searchText, prompt: "搜索标签")
                    .task(id: isLoadingTags ? searchText : "") { await 远程搜索标签() }
            case .releaseYear:
                releaseYearList
            }
        }
        .navigationTitle(Text(verbatim: condition.field.localizedTitle))
        .平台柔和滚动边缘(for: .top)
        .平台内联导航标题()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Label("取消", systemImage: "xmark")
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button {
                    if onSave(condition) {
                        dismiss()
                    }
                } label: {
                    Label("完成", systemImage: "checkmark")
                }
                .液态玻璃醒目按钮(in: Circle())
                .disabled(!condition.isConfigured || conflict != nil)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let conflict {
                Label {
                    Text(verbatim: 筛选冲突说明(conflict))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.footnote)
                .foregroundStyle(.red)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.regularMaterial)
                .accessibilityIdentifier("search.filter.conflict")
            }
        }
    }

    private func optionList(
        _ options: [VNDB筛选选项],
        field: 视觉小说筛选字段
    ) -> some View {
        平台滚动页面 {
            // 有搜索词时不显示骨架（可能只是没有结果），末尾的“正在加载”说明目录还没下载完
            if field == .tag, isLoadingTags, options.isEmpty, searchText.isEmpty {
                ForEach(0..<8, id: \.self) { index in
                    搜索筛选选项加载骨架行(index: index)
                }
            } else {
                ForEach(options) { option in
                    let title = optionTitle(option, field: field)
                    selectionRow(
                        title: title,
                        selected: condition.stringValues.contains(option.code),
                        identifier: "search.filter.\(field.rawValue).\(option.code)"
                    ) {
                        condition.stringValues = toggled(
                            option.code,
                            in: condition.stringValues
                        )
                    }
                }
                if field == .tag, isLoadingTags {
                    搜索筛选目录加载中行(title: String(localized: "正在加载所有标签…"))
                }
            }
        }
        .平台分组列表样式()
    }

    private var lengthList: some View {
        平台滚动页面 {
            Section {
                ForEach(篇幅筛选选项.all) { length in
                    selectionRow(
                        title: length.title,
                        detail: length.duration,
                        selected: condition.integerValues.contains(length.id),
                        identifier: "search.filter.length.\(length.id)"
                    ) {
                        condition.integerValues = toggled(
                            length.id,
                            in: condition.integerValues
                        )
                    }
                }
            }
        }
        .平台分组列表样式()
    }

    private var releaseYearList: some View {
        平台滚动页面 {
            ForEach(Array(stride(from: Calendar.current.component(.year, from: .now), through: 1985, by: -1)), id: \.self) { year in
                selectionRow(
                    title: 搜索发行年份显示文本(year),
                    selected: condition.integerValues.contains(year),
                    identifier: "search.filter.releaseYear.\(year)"
                ) {
                    condition.integerValues = toggled(year, in: condition.integerValues)
                }
            }
        }
        .平台分组列表样式()
    }

    private var developmentStatusList: some View {
        平台滚动页面 {
            Section {
                ForEach(0...2, id: \.self) { status in
                    selectionRow(
                        title: developmentStatusTitle(status),
                        selected: condition.integerValues.contains(status),
                        identifier: "search.filter.developmentStatus.\(status)"
                    ) {
                        condition.integerValues = toggled(
                            status,
                            in: condition.integerValues
                        )
                    }
                }
            }
        }
        .平台分组列表样式()
    }

    private var ratingList: some View {
        平台滚动页面 {
            Section("评分") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("评分范围", systemImage: "chart.bar.xaxis")
                        Spacer()
                        Text(verbatim: ratingRangeText)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    评分范围滑块(value: ratingRange)
                }
                .padding(.vertical, 4)
            }
        }
        .平台分组列表样式()
    }

    private var ratingRange: Binding<ClosedRange<Int>> {
        Binding(
            get: {
                let minimum = min(
                    max(condition.normalizedMinimumRating ?? 10, 10),
                    100
                )
                let maximum = min(
                    max(condition.normalizedMaximumRating ?? 100, minimum),
                    100
                )
                return minimum...maximum
            },
            set: { range in
                condition.minimumRating = range.lowerBound == 10
                    ? nil
                    : range.lowerBound
                condition.maximumRating = range.upperBound == 100
                    ? nil
                    : range.upperBound
            }
        )
    }

    private var ratingRangeText: String {
        let range = ratingRange.wrappedValue
        return String(
            format: "%.1f–%.1f",
            Double(range.lowerBound) / 10,
            Double(range.upperBound) / 10
        )
    }

    private func 已选优先(_ options: [VNDB筛选选项]) -> [VNDB筛选选项] {
        guard !初始已选.isEmpty else { return options }
        return options.filter { 初始已选.contains($0.code) } + options.filter { !初始已选.contains($0.code) }
    }

    /// 完整目录还没下载完时，在 VNDB 上按名称搜索，结果并进目录。
    private func 远程搜索标签() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isLoadingTags, !query.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled,
              let tags = try? await VNDB探索服务.shared.搜索标签(query) else { return }
        catalog = catalog.merging(VNDB搜索筛选目录(
            languages: [], platforms: [], tags: tags.map { VNDB筛选选项(code: $0.id, name: $0.name) }
        ))
    }

    private func filteredOptions(
        _ options: [VNDB筛选选项],
        field: 视觉小说筛选字段
    ) -> [VNDB筛选选项] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return options }
        return options.filter { option in
            option.code.localizedCaseInsensitiveContains(query)
                || option.name.localizedCaseInsensitiveContains(query)
                || optionTitle(option, field: field)
                    .localizedCaseInsensitiveContains(query)
        }
    }

    private func optionTitle(
        _ option: VNDB筛选选项,
        field: 视觉小说筛选字段
    ) -> String {
        switch field {
        case .language:
            return VNDB显示工具.语言名称(
                option.code,
                fallbackName: option.name
            )
        case .platform:
            return VNDB显示工具.平台名称(
                option.code,
                fallbackName: option.name
            )
        case .tag:
            return 搜索筛选标签显示名称(option)
        default:
            return option.name
        }
    }

    private func selectionRow(
        title: String,
        detail: String? = nil,
        selected: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(verbatim: title)
                    .foregroundStyle(.primary)
                Spacer()
                if let detail {
                    Text(verbatim: detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
                    .opacity(selected ? 1 : 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(selected ? "已选择" : "未选择")
        .accessibilityIdentifier(identifier)
    }

    private func toggled<Value: Hashable>(
        _ value: Value,
        in set: Set<Value>
    ) -> Set<Value> {
        var result = set
        if result.contains(value) {
            result.remove(value)
        } else {
            result.insert(value)
        }
        return result
    }
}

/// 条件列表末尾：完整的标签、特征目录还在后台下载。
private struct 搜索筛选目录加载中行: View {
    let title: String

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(verbatim: title)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct 搜索筛选选项加载骨架行: View {
    let index: Int

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.secondary.opacity(0.12))
                .frame(width: index.isMultiple(of: 2) ? 166 : 132, height: 16)
            Spacer()
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.secondary.opacity(0.1))
                .frame(width: 18, height: 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 3)
        .redacted(reason: .placeholder)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#if DEBUG
// MARK: - 预览

private struct 综合搜索筛选预览: View {
    let 筛选对象: 搜索范围
    @State private var filters = 视觉小说搜索筛选()
    @State private var characterFilters = 搜索扩展筛选()
    @State private var staffFilters = 搜索扩展筛选()
    @State private var producerFilters = 搜索扩展筛选()

    var body: some View {
        // 与搜索页弹出时一样放在导航栈里
        NavigationStack {
            综合搜索筛选页面(
                visualNovelFilters: $filters,
                characterFilters: $characterFilters,
                staffFilters: $staffFilters,
                producerFilters: $producerFilters,
                initialTarget: 筛选对象
            ) {}
        }
    }
}

#Preview("综合搜索筛选") {
    预览状态切换(搜索范围.allCases.map { scope in
        .init(scope.localizedTitle) { 综合搜索筛选预览(筛选对象: scope) }
    })
}
#endif

// MARK: - 动画、漫画与轻小说

private struct 作品筛选编辑上下文: Identifiable {
    let ruleID: UUID
    let condition: 作品筛选条件
    let isNew: Bool
    var id: UUID { condition.id }
}

/// 动画、漫画与轻小说列表的筛选，和视觉小说的筛选同一套设计：每组筛选条件是一句话
/// （显示或排除满足以下所有或任一条件的动画），在组里添加筛选项，多组之间都要满足。
struct 作品筛选页面: View {
    let 类型: 作品类型
    let onApply: (作品浏览筛选) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var filter: 作品浏览筛选
    @State private var editing: 作品筛选编辑上下文?
    @State private var conflictAlert: 筛选冲突提示?

    init(类型 type: 作品类型, filter: 作品浏览筛选, onApply: @escaping (作品浏览筛选) -> Void) {
        类型 = type
        self.onApply = onApply
        var initial = filter.适用于(type)
        if initial.rules.isEmpty { initial.rules = [作品筛选规则组()] }
        _filter = State(initialValue: initial)
    }

    var body: some View {
        平台滚动页面 {
            ForEach(filter.rules) { rule in
                ruleSection(rule)
            }

            Section {
                Button {
                    withAnimation { filter.rules.append(作品筛选规则组()) }
                } label: {
                    Label("添加筛选条件", systemImage: "plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } footer: {
                if filter.rules.count > 1 {
                    Text("需同时满足以上所有筛选条件。")
                }
            }
        }
        .平台分组列表样式()
        .navigationTitle("筛选")
        .平台柔和滚动边缘(for: .top)
        .平台内联导航标题()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Label("取消", systemImage: "xmark")
                }
            }

            ToolbarItem(placement: .平台主操作) {
                Menu {
                    Button(role: .destructive) {
                        withAnimation { filter.rules = [作品筛选规则组()] }
                    } label: {
                        Label("清除所有条件", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("更多")
                .disabled(filter.isEmpty)
            }

            ToolbarItem(placement: .confirmationAction) {
                Button {
                    apply()
                } label: {
                    Label("完成", systemImage: "checkmark")
                }
                .液态玻璃醒目按钮(in: Circle())
            }
        }
        .sheet(item: $editing) { context in
            NavigationStack {
                作品筛选条件编辑页面(类型: 类型, initialCondition: context.condition) { condition in
                    save(condition, context: context)
                }
            }
            .平台近全屏弹窗(dragIndicator: .visible)
        }
        .alert(item: $conflictAlert) { alert in
            Alert(title: Text(verbatim: alert.message))
        }
    }

    // MARK: 条件组

    private func binding(_ id: UUID) -> Binding<作品筛选规则组>? {
        guard let index = filter.rules.firstIndex(where: { $0.id == id }) else { return nil }
        return $filter.rules[index]
    }

    @ViewBuilder
    private func ruleSection(_ rule: 作品筛选规则组) -> some View {
        let number = (filter.rules.firstIndex { $0.id == rule.id } ?? 0) + 1
        let conflict = rule.isConfigured ? 作品浏览筛选.冲突(rule) : nil

        Section {
            sentence(rule)

            ForEach(rule.conditions) { condition in
                conditionRow(condition) {
                    editing = 作品筛选编辑上下文(ruleID: rule.id, condition: condition, isNew: false)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        withAnimation { binding(rule.id)?.wrappedValue.conditions.removeAll { $0.id == condition.id } }
                    } label: {
                        Label("删除筛选项", systemImage: "trash")
                    }
                }
            }

            addConditionMenu(rule)
        } header: {
            HStack {
                Label {
                    Text(verbatim: "\(String(localized: "筛选条件"))\(number)")
                } icon: {
                    Image(systemName: conflict == nil
                        ? "line.3.horizontal.decrease.circle"
                        : "exclamationmark.triangle.fill")
                }
                .foregroundStyle(conflict == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                Spacer()
                Button(role: .destructive) {
                    withAnimation { filter.rules.removeAll { $0.id == rule.id } }
                } label: {
                    Image(systemName: "trash")
                        .imageScale(.small)
                        .frame(width: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除筛选条件")
            }
            .textCase(nil)
        } footer: {
            if let conflict {
                Text(verbatim: conflict)
                    .foregroundStyle(.red)
                    .textCase(nil)
            }
        }
    }

    private func sentence(_ rule: 作品筛选规则组) -> some View {
        筛选句子布局(horizontalSpacing: 0, verticalSpacing: 6) {
            let parts = 筛选句子片段.拆分(String(localized: "%1$@满足以下%2$@条件的%3$@。"))
            ForEach(parts.indices, id: \.self) { index in
                switch parts[index] {
                case .文本(let text):
                    Text(verbatim: text)
                case .显示方式:
                    choiceMenu(
                        title: rule.isExcluded ? String(localized: "排除") : String(localized: "显示"),
                        label: "显示方式"
                    ) {
                        Picker("显示方式", selection: Binding(
                            get: { rule.isExcluded },
                            set: { value in binding(rule.id)?.wrappedValue.isExcluded = value }
                        )) {
                            Text("显示").tag(false)
                            Text("排除").tag(true)
                        }
                    }
                case .匹配方式:
                    choiceMenu(
                        title: rule.matchMode.localizedShortTitle,
                        label: "匹配条件"
                    ) {
                        Picker("匹配条件", selection: Binding(
                            get: { rule.matchMode },
                            set: { value in binding(rule.id)?.wrappedValue.matchMode = value }
                        )) {
                            Text("所有").tag(视觉小说筛选匹配方式.all)
                            Text("任一").tag(视觉小说筛选匹配方式.any)
                        }
                    }
                case .筛选对象:
                    Text(verbatim: 类型.localizedTitle)
                }
            }
        }
        .font(.body)
    }

    private func choiceMenu<Content: View>(
        title: String,
        label: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Menu {
            content()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: title)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
            }
            .foregroundStyle(.tint)
        }
        .fixedSize()
        .layoutValue(key: 筛选句子选项布局值.self, value: true)
        .accessibilityLabel(label)
        .accessibilityValue(Text(verbatim: title))
    }

    private func addConditionMenu(_ rule: 作品筛选规则组) -> some View {
        Menu {
            ForEach(作品筛选字段.可用字段(for: 类型)) { field in
                Button {
                    editing = 作品筛选编辑上下文(ruleID: rule.id, condition: 作品筛选条件(field: field), isNew: true)
                } label: {
                    Label(field.localizedTitle, systemImage: field.systemImage)
                }
                .disabled(rule.conditions.contains { $0.field == field } || (rule.isExcluded && !field.可以排除))
            }
        } label: {
            Label("添加筛选项", systemImage: "plus")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func conditionRow(_ condition: 作品筛选条件, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: condition.field.systemImage)
                    .foregroundStyle(.tint)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: condition.field.localizedTitle)
                        .foregroundStyle(.primary)
                    Text(verbatim: summary(condition))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func summary(_ condition: 作品筛选条件) -> String {
        func titles(_ options: [作品浏览筛选.选项]) -> String {
            ListFormatter.localizedString(byJoining: options.filter { condition.values.contains($0.值) }.map(\.标题))
        }
        switch condition.field {
        case .标签:
            return ListFormatter.localizedString(byJoining: condition.values.sorted().map(AniList标签.显示名称))
        case .格式: return titles(作品浏览筛选.格式选项(for: 类型))
        case .状态: return titles(作品浏览筛选.状态选项(for: 类型))
        case .季度: return titles(作品浏览筛选.季度选项)
        case .地区: return titles(作品浏览筛选.地区选项)
        case .时间:
            switch (condition.minimum, condition.maximum) {
            case let (from?, to?): return from == to ? String(from) : "\(from)–\(to)"
            case let (from?, nil): return String(localized: "\(String(from))年以后")
            case let (nil, to?): return String(localized: "\(String(to))年以前")
            case (nil, nil): return String(localized: "未设置")
            }
        case .评分:
            switch (condition.minimum, condition.maximum) {
            case let (minimum?, maximum?):
                return String(format: "%.1f–%.1f", Double(minimum) / 10, Double(maximum) / 10)
            case let (minimum?, nil):
                let value = String(format: "%.1f", Double(minimum) / 10)
                return String(localized: "不低于\(value)")
            case let (nil, maximum?):
                let value = String(format: "%.1f", Double(maximum) / 10)
                return String(localized: "不高于\(value)")
            case (nil, nil):
                return String(localized: "未设置")
            }
        }
    }

    private func save(_ condition: 作品筛选条件, context: 作品筛选编辑上下文) {
        guard let rule = binding(context.ruleID) else { return }
        if context.isNew {
            rule.wrappedValue.conditions.append(condition)
        } else if let index = rule.wrappedValue.conditions.firstIndex(where: { $0.id == condition.id }) {
            rule.wrappedValue.conditions[index] = condition
        }
    }

    private func apply() {
        var result = filter
        result.rules.removeAll { !$0.isConfigured }
        for index in result.rules.indices {
            result.rules[index].conditions.removeAll { !$0.isConfigured }
        }
        if let conflict = result.第一个冲突 {
            conflictAlert = 筛选冲突提示(message: String(localized: "筛选条件\(conflict.序号)：\(conflict.说明)"))
            return
        }
        onApply(result)
    }
}

/// 编辑动画、漫画与轻小说的一个筛选项。类型与标签可以搜索，按 AniList 的分类列出。
private struct 作品筛选条件编辑页面: View {
    let 类型: 作品类型
    let onSave: (作品筛选条件) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var condition: 作品筛选条件
    @State private var searchText = ""

    init(类型 type: 作品类型, initialCondition: 作品筛选条件, onSave: @escaping (作品筛选条件) -> Void) {
        类型 = type
        self.onSave = onSave
        _condition = State(initialValue: initialCondition)
    }

    private static let 年份: [Int] = Array((1960...(Calendar.current.component(.year, from: .now) + 2)).reversed())

    var body: some View {
        Group {
            switch condition.field {
            case .标签:
                tagList
                    .searchable(text: $searchText, prompt: "搜索类型与标签")
            case .格式: optionList(作品浏览筛选.格式选项(for: 类型))
            case .状态: optionList(作品浏览筛选.状态选项(for: 类型))
            case .季度: optionList(作品浏览筛选.季度选项)
            case .地区: optionList(作品浏览筛选.地区选项)
            case .时间: yearList
            case .评分: ratingList
            }
        }
        .navigationTitle(Text(verbatim: condition.field.localizedTitle))
        .平台柔和滚动边缘(for: .top)
        .平台内联导航标题()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Label("取消", systemImage: "xmark")
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    onSave(condition)
                    dismiss()
                } label: {
                    Label("完成", systemImage: "checkmark")
                }
                .液态玻璃醒目按钮(in: Circle())
                .disabled(!condition.isConfigured)
            }
        }
    }

    private func matches(_ tag: String) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return AniList标签.显示名称(tag).localizedCaseInsensitiveContains(query)
            || tag.localizedCaseInsensitiveContains(query)
    }

    /// 类型在最前面，后面是 AniList 标签的各个分类。
    private var tagList: some View {
        平台滚动页面 {
            let genres = 作品浏览筛选.类型名称.filter(matches)
            if !genres.isEmpty {
                Section("类型") {
                    ForEach(genres, id: \.self) { tag in tagRow(tag) }
                }
            }
            ForEach(AniList标签.目录, id: \.分类) { group in
                let tags = group.标签.filter(matches)
                if !tags.isEmpty {
                    Section(AniList标签.分类名称(group.分类)) {
                        ForEach(tags, id: \.self) { tag in tagRow(tag) }
                    }
                }
            }
        }
        .平台分组列表样式()
    }

    private func tagRow(_ tag: String) -> some View {
        selectionRow(title: AniList标签.显示名称(tag), selected: condition.values.contains(tag)) {
            toggle(tag)
        }
    }

    private func optionList(_ options: [作品浏览筛选.选项]) -> some View {
        平台滚动页面 {
            Section {
                ForEach(options) { option in
                    selectionRow(title: option.标题, selected: condition.values.contains(option.值)) {
                        if condition.field.单选 {
                            condition.values = condition.values.contains(option.值) ? [] : [option.值]
                        } else {
                            toggle(option.值)
                        }
                    }
                }
            } footer: {
                if condition.field.单选 {
                    Text("只能选择一个。")
                }
            }
        }
        .平台分组列表样式()
    }

    private var yearList: some View {
        平台滚动页面 {
            Section {
                Picker("从", selection: Binding(
                    get: { condition.minimum },
                    set: { value in
                        condition.minimum = value
                        if let value, let maximum = condition.maximum, maximum < value { condition.maximum = value }
                    }
                )) {
                    Text("不限").tag(Int?.none)
                    ForEach(Self.年份, id: \.self) { Text(verbatim: String($0)).tag(Optional($0)) }
                }
                Picker("到", selection: Binding(
                    get: { condition.maximum },
                    set: { value in
                        condition.maximum = value
                        if let value, let minimum = condition.minimum, minimum > value { condition.minimum = value }
                    }
                )) {
                    Text("不限").tag(Int?.none)
                    ForEach(Self.年份, id: \.self) { Text(verbatim: String($0)).tag(Optional($0)) }
                }
            } footer: {
                Text(类型 == .anime ? "按开始放送的年份筛选。" : "按开始连载的年份筛选。")
            }
        }
        .平台分组列表样式()
    }

    private var ratingList: some View {
        平台滚动页面 {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("评分范围", systemImage: "chart.bar.xaxis")
                        Spacer()
                        Text(verbatim: String(format: "%.1f–%.1f", Double(ratingRange.wrappedValue.lowerBound) / 10, Double(ratingRange.wrappedValue.upperBound) / 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    评分范围滑块(value: ratingRange)
                }
                .padding(.vertical, 4)
            } header: {
                Text("评分")
            } footer: {
                Text("评分是AniList上的平均分，换算成10分制。")
            }
        }
        .平台分组列表样式()
    }

    private var ratingRange: Binding<ClosedRange<Int>> {
        Binding(
            get: {
                let minimum = min(max(condition.minimum ?? 10, 10), 100)
                let maximum = min(max(condition.maximum ?? 100, minimum), 100)
                return minimum...maximum
            },
            set: { range in
                condition.minimum = range.lowerBound == 10 ? nil : range.lowerBound
                condition.maximum = range.upperBound == 100 ? nil : range.upperBound
            }
        )
    }

    private func toggle(_ value: String) {
        if condition.values.contains(value) { condition.values.remove(value) } else { condition.values.insert(value) }
    }

    private func selectionRow(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(verbatim: title)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
                    .opacity(selected ? 1 : 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(selected ? "已选择" : "未选择")
    }
}
