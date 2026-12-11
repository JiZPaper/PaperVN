import SwiftUI

/// 和 iPad 搜索的高级筛选相同：若干个筛选条件（之间都要满足），每个条件写成一句话
/// “显示／排除 满足以下 所有／任一 条件的视觉小说。”，下面列出筛选项，点按筛选项编辑要选的值。
/// 视觉小说、角色、制作人员、会社（VNDB）与动画、漫画、轻小说（AniList）各用自己的筛选项。
/// Mac 上是一个弹窗，底部是“清除所有条件”“取消”“完成”，编辑筛选项是再弹出的小窗口。
struct Mac高级筛选: View {
    enum 筛选对象 {
        case 视觉小说
        case 扩展(搜索范围)
        case 作品(作品类型)
    }

    let 对象: 筛选对象
    @State private var 视觉小说: 视觉小说搜索筛选
    @State private var 扩展: 搜索扩展筛选
    @State private var 作品: 作品浏览筛选
    private let 应用视觉小说: ((视觉小说搜索筛选) -> Void)?
    private let 应用扩展: ((搜索扩展筛选) -> Void)?
    private let 应用作品: ((作品浏览筛选) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var 目录 = VNDB搜索筛选目录.builtIn
    @State private var 正在载入标签 = true
    @State private var 正在载入特征 = true
    @State private var 编辑中: Mac筛选编辑上下文?
    @State private var 冲突提示: String?

    init(视觉小说 filter: 视觉小说搜索筛选, 应用: @escaping (视觉小说搜索筛选) -> Void) {
        对象 = .视觉小说
        var initial = filter
        if initial.rules.isEmpty { initial.rules = [视觉小说筛选规则组()] }
        _视觉小说 = State(initialValue: initial)
        _扩展 = State(initialValue: .init())
        _作品 = State(initialValue: .init())
        应用视觉小说 = 应用
        应用扩展 = nil
        应用作品 = nil
    }

    init(扩展 scope: 搜索范围, filter: 搜索扩展筛选, 应用: @escaping (搜索扩展筛选) -> Void) {
        对象 = .扩展(scope)
        var initial = filter
        if initial.rules.isEmpty { initial.rules = [搜索扩展筛选规则组()] }
        _视觉小说 = State(initialValue: .init())
        _扩展 = State(initialValue: initial)
        _作品 = State(initialValue: .init())
        应用视觉小说 = nil
        应用扩展 = 应用
        应用作品 = nil
    }

    init(作品 type: 作品类型, filter: 作品浏览筛选, 应用: @escaping (作品浏览筛选) -> Void) {
        对象 = .作品(type)
        var initial = filter.适用于(type)
        if initial.rules.isEmpty { initial.rules = [作品筛选规则组()] }
        _视觉小说 = State(initialValue: .init())
        _扩展 = State(initialValue: .init())
        _作品 = State(initialValue: initial)
        应用视觉小说 = nil
        应用扩展 = nil
        应用作品 = 应用
    }

    private var 对象名称: String {
        switch 对象 {
        case .视觉小说: 搜索范围.visualNovel.localizedTitle
        case let .扩展(scope): scope.localizedTitle
        case let .作品(type): type.localizedTitle
        }
    }

    private var 规则数: Int {
        switch 对象 {
        case .视觉小说: 视觉小说.rules.count
        case .扩展: 扩展.rules.count
        case .作品: 作品.rules.count
        }
    }

    private var 没有任何条件: Bool {
        switch 对象 {
        case .视觉小说: !视觉小说.rules.contains { !$0.conditions.isEmpty }
        case .扩展: !扩展.rules.contains { !$0.conditions.isEmpty }
        case .作品: !作品.rules.contains { !$0.conditions.isEmpty }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                } header: {
                    Text("筛选")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)
                } footer: {
                    Text(verbatim: String.localizedStringWithFormat(String(localized: "搜索结果只包含符合条件的%@。"), 对象名称))
                }

                switch 对象 {
                case .视觉小说: 视觉小说规则
                case let .扩展(scope): 扩展规则(scope)
                case let .作品(type): 作品规则(type)
                }

                Section {
                    Button {
                        添加规则()
                    } label: {
                        Label("添加筛选条件", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                } footer: {
                    if 规则数 > 1 {
                        Text("需同时满足以上所有筛选条件。")
                    }
                }
            }
            .formStyle(.grouped)
            .scrollEdgeEffectStyle(.soft, for: .top)

            Divider()
            HStack {
                Button("清除所有条件", role: .destructive) {
                    withAnimation { 清除() }
                }
                .disabled(没有任何条件)
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("完成") { 完成() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 620)
        .sheet(item: $编辑中) { context in
            Mac筛选条件编辑(上下文: context, 目录: 目录, 正在载入标签: 正在载入标签, 正在载入特征: 正在载入特征) { result in
                保存(result)
            }
        }
        .alert("筛选条件冲突", isPresented: Binding(get: { 冲突提示 != nil }, set: { if !$0 { 冲突提示 = nil } })) {
            Button("好") { 冲突提示 = nil }
        } message: {
            Text(verbatim: 冲突提示 ?? "")
        }
        .task { await 载入目录() }
        #if DEBUG
        // `-MacFilterEditSample YES`：打开后直接编辑第一个筛选项（截图用）
        .task {
            guard UserDefaults.standard.bool(forKey: "MacFilterEditSample"), case .视觉小说 = 对象,
                  let rule = 视觉小说.rules.first, let condition = rule.conditions.first else { return }
            try? await Task.sleep(for: .seconds(1))
            编辑中 = .视觉小说(规则: rule.id, 条件: condition, 新建: false)
        }
        #endif
    }

    // MARK: 视觉小说

    @ViewBuilder
    private var 视觉小说规则: some View {
        let conflict = VNDB筛选冲突检测器.conflict(in: 视觉小说)
        ForEach(Array(视觉小说.rules.enumerated()), id: \.element.id) { index, rule in
            Mac筛选规则分区(
                序号: index + 1,
                对象名称: 对象名称,
                排除: Binding(get: { rule.isExcluded }, set: { 设置视觉小说规则(rule.id, 匹配: rule.matchMode, 排除: $0) }),
                匹配: Binding(get: { rule.matchMode }, set: { 设置视觉小说规则(rule.id, 匹配: $0, 排除: rule.isExcluded) }),
                冲突: conflict?.ruleIndices.contains(index) == true ? String(localized: "此筛选条件中的设置互相冲突。") : nil,
                删除规则: { withAnimation { 视觉小说.rules.removeAll { $0.id == rule.id } } }
            ) {
                ForEach(rule.conditions) { condition in
                    Mac筛选项行(
                        图标: condition.field.systemImage, 标题: condition.field.localizedTitle, 摘要: Mac筛选摘要.视觉小说(condition, 目录: 目录),
                        编辑: { 编辑中 = .视觉小说(规则: rule.id, 条件: condition, 新建: false) },
                        删除: { 删除视觉小说条件(condition.id, 规则: rule.id) }
                    )
                }
                Menu {
                    ForEach(视觉小说筛选字段.availableFields) { field in
                        Button(field.localizedTitle, systemImage: field.systemImage) {
                            编辑中 = .视觉小说(规则: rule.id, 条件: 视觉小说筛选条件(field: field), 新建: true)
                        }
                        .disabled(rule.conditions.contains { $0.field == field })
                    }
                } label: {
                    Label("添加筛选项", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
    }

    private func 设置视觉小说规则(_ id: UUID, 匹配: 视觉小说筛选匹配方式, 排除: Bool) {
        guard let index = 视觉小说.rules.firstIndex(where: { $0.id == id }) else { return }
        if let conflict = VNDB筛选冲突检测器.conflict(afterSetting: 匹配, isExcluded: 排除, inRule: id, filters: 视觉小说) {
            冲突提示 = Mac筛选摘要.冲突说明(conflict)
            return
        }
        视觉小说.rules[index].matchMode = 匹配
        视觉小说.rules[index].isExcluded = 排除
    }

    private func 删除视觉小说条件(_ conditionID: UUID, 规则 ruleID: UUID) {
        guard let index = 视觉小说.rules.firstIndex(where: { $0.id == ruleID }) else { return }
        withAnimation { 视觉小说.rules[index].conditions.removeAll { $0.id == conditionID } }
    }

    // MARK: 角色、制作人员、会社

    @ViewBuilder
    private func 扩展规则(_ scope: 搜索范围) -> some View {
        ForEach(Array(扩展.rules.enumerated()), id: \.element.id) { index, rule in
            Mac筛选规则分区(
                序号: index + 1,
                对象名称: 对象名称,
                排除: 扩展规则绑定(rule.id, \.isExcluded, 默认: rule.isExcluded),
                匹配: 扩展规则绑定(rule.id, \.matchMode, 默认: rule.matchMode),
                冲突: nil,
                删除规则: { withAnimation { 扩展.rules.removeAll { $0.id == rule.id } } }
            ) {
                ForEach(rule.conditions) { condition in
                    Mac筛选项行(
                        图标: condition.field.systemImage, 标题: condition.field.localizedTitle(for: scope),
                        摘要: Mac筛选摘要.扩展(condition, 目录: 目录),
                        编辑: { 编辑中 = .扩展(范围: scope, 规则: rule.id, 条件: condition, 新建: false) },
                        删除: {
                            guard let i = 扩展.rules.firstIndex(where: { $0.id == rule.id }) else { return }
                            withAnimation { 扩展.rules[i].conditions.removeAll { $0.id == condition.id } }
                        }
                    )
                }
                Menu {
                    ForEach(搜索扩展筛选字段.available(for: scope)) { field in
                        Button(field.localizedTitle(for: scope), systemImage: field.systemImage) {
                            编辑中 = .扩展(范围: scope, 规则: rule.id, 条件: 搜索扩展筛选条件(field: field), 新建: true)
                        }
                        .disabled(rule.conditions.contains { $0.field == field })
                    }
                } label: {
                    Label("添加筛选项", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
    }

    private func 扩展规则绑定<Value>(_ id: UUID, _ keyPath: WritableKeyPath<搜索扩展筛选规则组, Value>, 默认: Value) -> Binding<Value> {
        Binding(
            get: { 扩展.rules.first { $0.id == id }?[keyPath: keyPath] ?? 默认 },
            set: { value in
                guard let index = 扩展.rules.firstIndex(where: { $0.id == id }) else { return }
                扩展.rules[index][keyPath: keyPath] = value
            }
        )
    }

    // MARK: 动画、漫画、轻小说

    @ViewBuilder
    private func 作品规则(_ type: 作品类型) -> some View {
        ForEach(Array(作品.rules.enumerated()), id: \.element.id) { index, rule in
            Mac筛选规则分区(
                序号: index + 1,
                对象名称: 对象名称,
                排除: 作品规则绑定(rule.id, \.isExcluded, 默认: rule.isExcluded),
                匹配: 作品规则绑定(rule.id, \.matchMode, 默认: rule.matchMode),
                冲突: rule.isConfigured ? 作品浏览筛选.冲突(rule) : nil,
                删除规则: { withAnimation { 作品.rules.removeAll { $0.id == rule.id } } }
            ) {
                ForEach(rule.conditions) { condition in
                    Mac筛选项行(
                        图标: condition.field.systemImage, 标题: condition.field.localizedTitle,
                        摘要: Mac筛选摘要.作品(condition, 类型: type),
                        编辑: { 编辑中 = .作品(类型: type, 规则: rule.id, 条件: condition, 新建: false) },
                        删除: {
                            guard let i = 作品.rules.firstIndex(where: { $0.id == rule.id }) else { return }
                            withAnimation { 作品.rules[i].conditions.removeAll { $0.id == condition.id } }
                        }
                    )
                }
                Menu {
                    ForEach(作品筛选字段.可用字段(for: type)) { field in
                        Button(field.localizedTitle, systemImage: field.systemImage) {
                            编辑中 = .作品(类型: type, 规则: rule.id, 条件: 作品筛选条件(field: field), 新建: true)
                        }
                        .disabled(rule.conditions.contains { $0.field == field } || (rule.isExcluded && !field.可以排除))
                    }
                } label: {
                    Label("添加筛选项", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
    }

    private func 作品规则绑定<Value>(_ id: UUID, _ keyPath: WritableKeyPath<作品筛选规则组, Value>, 默认: Value) -> Binding<Value> {
        Binding(
            get: { 作品.rules.first { $0.id == id }?[keyPath: keyPath] ?? 默认 },
            set: { value in
                guard let index = 作品.rules.firstIndex(where: { $0.id == id }) else { return }
                作品.rules[index][keyPath: keyPath] = value
            }
        )
    }

    // MARK: 操作

    private func 添加规则() {
        withAnimation {
            switch 对象 {
            case .视觉小说: 视觉小说.rules.append(视觉小说筛选规则组())
            case .扩展: 扩展.rules.append(搜索扩展筛选规则组())
            case .作品: 作品.rules.append(作品筛选规则组())
            }
        }
    }

    private func 清除() {
        switch 对象 {
        case .视觉小说:
            视觉小说.rules = [视觉小说筛选规则组()]
            视觉小说.发行版本规则 = .init()
        case .扩展: 扩展.rules = [搜索扩展筛选规则组()]
        case .作品: 作品.rules = [作品筛选规则组()]
        }
    }

    private func 保存(_ result: Mac筛选编辑上下文) {
        switch result {
        case let .视觉小说(ruleID, condition, isNew):
            if let conflict = VNDB筛选冲突检测器.conflict(afterSetting: condition, inRule: ruleID, filters: 视觉小说) {
                冲突提示 = Mac筛选摘要.冲突说明(conflict)
                return
            }
            guard let index = 视觉小说.rules.firstIndex(where: { $0.id == ruleID }) else { return }
            if isNew {
                视觉小说.rules[index].conditions.append(condition)
            } else if let i = 视觉小说.rules[index].conditions.firstIndex(where: { $0.id == condition.id }) {
                视觉小说.rules[index].conditions[i] = condition
            }
        case let .扩展(_, ruleID, condition, isNew):
            guard let index = 扩展.rules.firstIndex(where: { $0.id == ruleID }) else { return }
            if isNew {
                扩展.rules[index].conditions.append(condition)
            } else if let i = 扩展.rules[index].conditions.firstIndex(where: { $0.id == condition.id }) {
                扩展.rules[index].conditions[i] = condition
            }
        case let .作品(_, ruleID, condition, isNew):
            guard let index = 作品.rules.firstIndex(where: { $0.id == ruleID }) else { return }
            if isNew {
                作品.rules[index].conditions.append(condition)
            } else if let i = 作品.rules[index].conditions.firstIndex(where: { $0.id == condition.id }) {
                作品.rules[index].conditions[i] = condition
            }
        }
    }

    /// 只保留设置好的条件；有冲突时提示，不关闭
    private func 完成() {
        switch 对象 {
        case .视觉小说:
            var result = 视觉小说
            result.rules.removeAll { !$0.isConfigured }
            if let conflict = VNDB筛选冲突检测器.conflict(in: result) {
                冲突提示 = Mac筛选摘要.冲突说明(conflict)
                return
            }
            应用视觉小说?(result)
        case .扩展:
            var result = 扩展
            result.rules.removeAll { !$0.isConfigured }
            应用扩展?(result)
        case .作品:
            var result = 作品
            result.rules.removeAll { !$0.isConfigured }
            for index in result.rules.indices {
                result.rules[index].conditions.removeAll { !$0.isConfigured }
            }
            if let conflict = result.第一个冲突 {
                冲突提示 = String(localized: "筛选条件\(conflict.序号)：\(conflict.说明)")
                return
            }
            应用作品?(result)
        }
        dismiss()
    }

    /// 和 iPad 相同：有完整的标签、特征目录就直接用（过期了在后台刷新）；没有时先载入最常用的一页，完整目录在后台下载
    private func 载入目录() async {
        let service = VNDB探索服务.shared
        let cachedTags = service.已缓存标签目录()
        let cachedTraits = service.已缓存特征目录()
        if let cachedTags { 合并标签(cachedTags) }
        if let cachedTraits { 合并特征(cachedTraits) }
        正在载入标签 = cachedTags == nil
        正在载入特征 = cachedTraits == nil
        async let loadedCatalog = try? await VNDB服务.shared.获取搜索筛选目录()
        if cachedTags == nil, let popular = try? await service.标签(来源: .popular, 页码: 1, 每页: 100, 强制刷新: false) {
            合并标签(popular.results)
        }
        if cachedTraits == nil, let popular = try? await service.特征(来源: .popular, 页码: 1, 每页: 100, 强制刷新: false) {
            合并特征(popular.results)
        }
        // 先在主线程算好，async let 的初始化表达式不在主线程执行
        let 下载标签 = cachedTags == nil || service.标签目录需要刷新()
        let 下载特征 = cachedTraits == nil || service.特征目录需要刷新()
        let 刷新标签 = cachedTags != nil
        let 刷新特征 = cachedTraits != nil
        async let tagsDone: Void = 载入完整标签(需要: 下载标签, 刷新: 刷新标签)
        async let traitsDone: Void = 载入完整特征(需要: 下载特征, 刷新: 刷新特征)
        _ = await (tagsDone, traitsDone)
        if let base = await loadedCatalog { 目录 = 目录.merging(base) }
    }

    private func 载入完整标签(需要: Bool, 刷新: Bool) async {
        guard 需要 else { return }
        if let tags = try? await VNDB探索服务.shared.所有标签(强制刷新: 刷新) { 合并标签(tags) }
        正在载入标签 = false
    }

    private func 载入完整特征(需要: Bool, 刷新: Bool) async {
        guard 需要 else { return }
        if let traits = try? await VNDB探索服务.shared.所有特征(强制刷新: 刷新) { 合并特征(traits) }
        正在载入特征 = false
    }
    private func 合并标签(_ tags: [探索标签]) {
        let options = tags.map { VNDB筛选选项(code: $0.id, name: $0.name) }
        guard options != 目录.tags else { return }
        目录 = 目录.merging(VNDB搜索筛选目录(languages: [], platforms: [], tags: options))
    }

    private func 合并特征(_ traits: [探索特征]) {
        let options = traits.map { VNDB筛选选项(code: $0.id, name: $0.name) }
        guard options != 目录.traits else { return }
        目录 = 目录.merging(VNDB搜索筛选目录(languages: [], platforms: [], traits: options))
    }
}

/// 正在编辑的筛选项（编辑完成后带着改好的条件交回来）
enum Mac筛选编辑上下文: Identifiable {
    case 视觉小说(规则: UUID, 条件: 视觉小说筛选条件, 新建: Bool)
    case 扩展(范围: 搜索范围, 规则: UUID, 条件: 搜索扩展筛选条件, 新建: Bool)
    case 作品(类型: 作品类型, 规则: UUID, 条件: 作品筛选条件, 新建: Bool)

    var id: UUID {
        switch self {
        case let .视觉小说(_, condition, _): condition.id
        case let .扩展(_, _, condition, _): condition.id
        case let .作品(_, _, condition, _): condition.id
        }
    }
}

// MARK: - 条件组与筛选项

/// 一个筛选条件：标题行（第几个条件、删除），一句话（显示／排除、所有／任一），下面是筛选项与“添加筛选项”。
private struct Mac筛选规则分区<Content: View>: View {
    let 序号: Int
    let 对象名称: String
    @Binding var 排除: Bool
    @Binding var 匹配: 视觉小说筛选匹配方式
    let 冲突: String?
    let 删除规则: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Section {
            句子
            content()
        } header: {
            HStack {
                Label {
                    Text(verbatim: "\(String(localized: "筛选条件"))\(序号)")
                } icon: {
                    Image(systemName: 冲突 == nil ? "line.3.horizontal.decrease" : "exclamationmark.triangle.fill")
                }
                .foregroundStyle(冲突 == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                Spacer()
                Button(role: .destructive, action: 删除规则) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("删除筛选条件")
                .accessibilityLabel("删除筛选条件")
            }
        } footer: {
            if let 冲突 {
                Text(verbatim: 冲突).foregroundStyle(.red)
            }
        }
    }

    /// “%1$@满足以下%2$@条件的%3$@。”：各语言的语序不同，按占位符拆开，选项放在原位
    private var 句子: some View {
        Mac流式布局(间距: 0, 行距: 4) {
            ForEach(Array(Mac筛选句子.拆分(String(localized: "%1$@满足以下%2$@条件的%3$@。")).enumerated()), id: \.offset) { _, part in
                switch part {
                case let .文本(text):
                    Text(verbatim: text)
                case .显示方式:
                    选项菜单(排除 ? String(localized: "排除") : String(localized: "显示")) {
                        Picker("显示方式", selection: $排除) {
                            Text("显示").tag(false)
                            Text("排除").tag(true)
                        }
                        .pickerStyle(.inline)
                    }
                case .匹配方式:
                    选项菜单(匹配.localizedShortTitle) {
                        Picker("匹配条件", selection: $匹配) {
                            Text("所有").tag(视觉小说筛选匹配方式.all)
                            Text("任一").tag(视觉小说筛选匹配方式.any)
                        }
                        .pickerStyle(.inline)
                    }
                case .筛选对象:
                    Text(verbatim: 对象名称)
                }
            }
        }
    }

    private func 选项菜单<Items: View>(_ title: String, @ViewBuilder items: () -> Items) -> some View {
        // 和 iPad 相同：强调色的文字加上下箭头，看得出可以点按选择
        Menu {
            items()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(verbatim: title)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
            }
            .foregroundStyle(.tint)
        }
        // plain：标签按原样绘制（文字在前、箭头在后，强调色），和前后的文字一样高、基线对齐
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// 一个筛选项：图标、名称与已选的值；点按编辑，右边可以删除
private struct Mac筛选项行: View {
    let 图标: String
    let 标题: String
    let 摘要: String
    let 编辑: () -> Void
    let 删除: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: 编辑) {
                HStack(spacing: 10) {
                    Image(systemName: 图标)
                        .foregroundStyle(.tint)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: 标题)
                        Text(verbatim: 摘要)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button("编辑", action: 编辑)
                .controlSize(.small)
            Button(action: 删除) {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("删除筛选项")
            .accessibilityLabel("删除筛选项")
        }
        .contextMenu {
            Button("编辑", action: 编辑)
            Button("删除筛选项", role: .destructive, action: 删除)
        }
    }
}

/// 句子模板按占位符拆开（和 iPad 的筛选句子相同）
enum Mac筛选句子: Hashable {
    case 文本(String)
    case 显示方式
    case 匹配方式
    case 筛选对象

    static func 拆分(_ template: String) -> [Mac筛选句子] {
        var result: [Mac筛选句子] = []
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

    /// 按词切分，让以空格分词的语言可以在词间换行
    private static func appendText(_ text: Substring, to result: inout [Mac筛选句子]) {
        var token = ""
        for character in text {
            if !character.isWhitespace, token.last?.isWhitespace == true {
                result.append(.文本(token))
                token = ""
            }
            token.append(character)
        }
        if !token.isEmpty { result.append(.文本(token)) }
    }
}

// MARK: - 摘要与选项（和 iPad 相同）

enum Mac筛选摘要 {
    static func 冲突说明(_ conflict: 视觉小说筛选冲突) -> String {
        let numbers = ListFormatter.localizedString(byJoining: conflict.ruleIndices.map { String($0 + 1) })
        return String.localizedStringWithFormat(String(localized: "筛选条件%@中的设置互相冲突。请调整其中一项。"), numbers)
    }

    static func 标签名称(_ option: VNDB筛选选项) -> String {
        let tag = 视觉小说标签(id: option.code, name: option.name, rating: 0, spoiler: 0, lie: nil, category: nil)
        return VNDB标签人工翻译.界面译文(for: tag) ?? option.name
    }

    static func 月份(_ month: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        let symbols = calendar.standaloneMonthSymbols
        return symbols.indices.contains(month - 1) ? symbols[month - 1] : "\(month)"
    }

    static func 评分(_ minimum: Int?, _ maximum: Int?) -> String {
        switch (minimum, maximum) {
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

    static let 篇幅: [(id: Int, 标题: String, 时长: String)] = [
        (1, String(localized: "超短篇"), String(localized: "小于约2小时")),
        (2, String(localized: "短篇"), String(localized: "约2～10小时")),
        (3, String(localized: "中篇"), String(localized: "约10～30小时")),
        (4, String(localized: "长篇"), String(localized: "约30～50小时")),
        (5, String(localized: "超长篇"), String(localized: "大于约50小时")),
    ]

    static func 视觉小说(_ condition: 视觉小说筛选条件, 目录: VNDB搜索筛选目录) -> String {
        switch condition.field {
        case .language:
            return ListFormatter.localizedString(byJoining: condition.normalizedStringValues.map { code in
                VNDB显示工具.语言名称(code, fallbackName: 目录.languages.first { $0.code == code }?.name)
            })
        case .platform:
            return ListFormatter.localizedString(byJoining: condition.normalizedStringValues.map { code in
                VNDB显示工具.平台名称(code, fallbackName: 目录.platforms.first { $0.code == code }?.name)
            })
        case .length:
            return ListFormatter.localizedString(byJoining: condition.normalizedIntegerValues.compactMap { value in
                篇幅.first { $0.id == value }?.标题
            })
        case .rating:
            return 评分(condition.normalizedMinimumRating, condition.normalizedMaximumRating)
        case .developmentStatus:
            return ListFormatter.localizedString(byJoining: condition.normalizedIntegerValues.map(developmentStatusTitle))
        case .tag:
            return ListFormatter.localizedString(byJoining: condition.normalizedStringValues.map { code in
                目录.tags.first { $0.code == code }.map(标签名称) ?? code
            })
        case .releaseYear:
            return ListFormatter.localizedString(byJoining: condition.normalizedIntegerValues.map(搜索发行年份显示文本))
        }
    }

    static func 扩展值名称(_ field: 搜索扩展筛选字段, _ value: String, 目录: VNDB搜索筛选目录) -> String {
        switch field {
        case .birthday: return Int(value).map(月份) ?? value
        case .language: return VNDB显示工具.语言名称(value)
        case .platform: return VNDB显示工具.平台名称(value)
        case .role:
            return (Mac扩展筛选选项.角色类型 + Mac扩展筛选选项.职位).first { $0.code == value }?.name ?? value
        case .trait:
            let source = 目录.traits.first { $0.code == value }?.name ?? value
            return VNDB特征人工翻译.界面译文(source) ?? source
        case .releaseTime:
            return value == "recent" ? String(localized: "最近发行") : String(localized: "即将发行")
        case .releaseAttribute:
            return value == "freeware" ? String(localized: "免费版本") : String(localized: "官方版本")
        case .type:
            return Mac扩展筛选选项.会社类型名称(value)
        }
    }

    static func 扩展(_ condition: 搜索扩展筛选条件, 目录: VNDB搜索筛选目录) -> String {
        ListFormatter.localizedString(byJoining: condition.normalizedStringValues.map { 扩展值名称(condition.field, $0, 目录: 目录) })
    }

    static func 作品(_ condition: 作品筛选条件, 类型: 作品类型) -> String {
        func titles(_ options: [作品浏览筛选.选项]) -> String {
            ListFormatter.localizedString(byJoining: options.filter { condition.values.contains($0.值) }.map(\.标题))
        }
        switch condition.field {
        case .标签: return ListFormatter.localizedString(byJoining: condition.values.sorted().map(AniList标签.显示名称))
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
        case .评分: return 评分(condition.minimum, condition.maximum)
        }
    }
}

// MARK: - 编辑筛选项

/// 编辑一个筛选项的小窗口：可多选的列表（标签、特征、语言、平台可以搜索），或者评分、年份范围。
private struct Mac筛选条件编辑: View {
    let 传入目录: VNDB搜索筛选目录
    let 正在载入标签: Bool
    let 正在载入特征: Bool
    let 保存: (Mac筛选编辑上下文) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var 上下文: Mac筛选编辑上下文
    @State private var 搜索 = ""

    init(上下文: Mac筛选编辑上下文, 目录: VNDB搜索筛选目录, 正在载入标签: Bool, 正在载入特征: Bool, 保存: @escaping (Mac筛选编辑上下文) -> Void) {
        _上下文 = State(initialValue: 上下文)
        self.传入目录 = 目录
        self.正在载入标签 = 正在载入标签
        self.正在载入特征 = 正在载入特征
        self.保存 = 保存
    }

    /// 完整目录还没下载完时在 VNDB 上搜到的标签、特征
    @State private var 远程目录 = VNDB搜索筛选目录(languages: [], platforms: [])

    private var 目录: VNDB搜索筛选目录 {
        远程目录.tags.isEmpty && 远程目录.traits.isEmpty ? 传入目录 : 传入目录.merging(远程目录)
    }

    /// 正在下载完整目录、且这一项是标签或特征时，搜索词也拿去 VNDB 上搜
    private var 远程搜索键: String {
        switch 上下文 {
        case let .视觉小说(_, condition, _) where condition.field == .tag && 正在载入标签: "tag|" + 搜索
        case let .扩展(_, _, condition, _) where condition.field == .trait && 正在载入特征: "trait|" + 搜索
        default: ""
        }
    }

    private func 远程搜索() async {
        let key = 远程搜索键
        let query = 搜索.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !query.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let service = VNDB探索服务.shared
        if key.hasPrefix("tag|") {
            guard let tags = try? await service.搜索标签(query) else { return }
            远程目录 = 远程目录.merging(VNDB搜索筛选目录(languages: [], platforms: [], tags: tags.map { VNDB筛选选项(code: $0.id, name: $0.name) }))
        } else {
            guard let traits = try? await service.搜索特征(query) else { return }
            远程目录 = 远程目录.merging(VNDB搜索筛选目录(languages: [], platforms: [], traits: traits.map { VNDB筛选选项(code: $0.id, name: $0.name) }))
        }
    }

    private var 显示目录加载中: Bool {
        switch 上下文 {
        case let .视觉小说(_, condition, _): condition.field == .tag && 正在载入标签
        case let .扩展(_, _, condition, _): condition.field == .trait && 正在载入特征
        case .作品: false
        }
    }

    private struct 选项: Identifiable {
        let id: String
        let 标题: String
        var 说明: String?
    }

    private struct 分组: Identifiable {
        let id: String
        let 标题: String?
        let 选项: [选项]
    }

    private var 标题: String {
        switch 上下文 {
        case let .视觉小说(_, condition, _): condition.field.localizedTitle
        case let .扩展(scope, _, condition, _): condition.field.localizedTitle(for: scope)
        case let .作品(_, _, condition, _): condition.field.localizedTitle
        }
    }

    private var 已设置: Bool {
        switch 上下文 {
        case let .视觉小说(_, condition, _): condition.isConfigured
        case let .扩展(_, _, condition, _): condition.isConfigured
        case let .作品(_, _, condition, _): condition.isConfigured
        }
    }

    private var 可搜索: Bool {
        switch 上下文 {
        case let .视觉小说(_, condition, _): [.language, .platform, .tag].contains(condition.field)
        case let .扩展(_, _, condition, _): condition.field.requiresSearch
        case let .作品(_, _, condition, _): condition.field == .标签
        }
    }

    /// 和 iPad 相同的完整文案（不拼接“搜索”和名称，各语言语序不同）
    private var 搜索提示: String {
        switch 上下文 {
        case let .视觉小说(_, condition, _):
            switch condition.field {
            case .language: String(localized: "搜索语言")
            case .platform: String(localized: "搜索平台")
            default: String(localized: "搜索标签")
            }
        case let .扩展(_, _, condition, _):
            switch condition.field {
            case .language: String(localized: "搜索语言")
            case .platform: String(localized: "搜索平台")
            default: String(localized: "搜索特征")
            }
        case .作品: String(localized: "搜索类型与标签")
        }
    }

    private var 载入中: Bool {
        switch 上下文 {
        case let .视觉小说(_, condition, _): condition.field == .tag && 正在载入标签 && 目录.tags.isEmpty
        case let .扩展(_, _, condition, _): condition.field == .trait && 正在载入特征 && 目录.traits.isEmpty
        case .作品: false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: 标题)
                .font(.headline)
                .padding(.top, 16)
                .padding(.bottom, 8)
            if 可搜索 {
                TextField("搜索", text: $搜索, prompt: Text(verbatim: 搜索提示))
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            内容
                .task(id: 远程搜索键) { await 远程搜索() }
            Divider()
            HStack {
                if 单选 {
                    Text("只能选择一个。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("完成") {
                    保存(上下文)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!已设置)
            }
            .padding(12)
        }
        .frame(width: 420, height: 520)
    }

    @ViewBuilder
    private var 内容: some View {
        switch 上下文 {
        case let .视觉小说(_, condition, _) where condition.field == .rating:
            评分编辑(最低: condition.minimumRating, 最高: condition.maximumRating) { minimum, maximum in
                修改视觉小说 { $0.minimumRating = minimum; $0.maximumRating = maximum }
            }
        case let .作品(type, _, condition, _) where condition.field == .评分:
            评分编辑(最低: condition.minimum, 最高: condition.maximum, 说明: String(localized: "评分是AniList上的平均分，换算成10分制。")) { minimum, maximum in
                修改作品 { $0.minimum = minimum; $0.maximum = maximum }
            }
            .id(type)
        case let .作品(type, _, condition, _) where condition.field == .时间:
            年份编辑(condition, 类型: type)
        default:
            if 载入中 {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                选项列表
            }
        }
    }

    // MARK: 多选列表

    private var 选项列表: some View {
        List {
            ForEach(过滤后分组) { group in
                if let title = group.标题 {
                    Section(title) { 行们(group.选项) }
                } else {
                    行们(group.选项)
                }
            }
            if 显示目录加载中 {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(verbatim: 正在载入标签 && 远程搜索键.hasPrefix("tag|")
                        ? String(localized: "正在加载所有标签…")
                        : String(localized: "正在加载所有特征…"))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
    }

    @ViewBuilder
    private func 行们(_ options: [选项]) -> some View {
        ForEach(options) { option in
            Button {
                切换(option.id)
            } label: {
                HStack {
                    Text(verbatim: option.标题)
                    Spacer()
                    if let detail = option.说明 {
                        Text(verbatim: detail).foregroundStyle(.secondary)
                    }
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .opacity(已选(option.id) ? 1 : 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(已选(option.id) ? "已选择" : "未选择")
        }
    }

    private var 过滤后分组: [分组] {
        let query = 搜索.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return 分组们 }
        return 分组们.compactMap { group in
            let options = group.选项.filter { $0.标题.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query) }
            return options.isEmpty ? nil : 分组(id: group.id, 标题: group.标题, 选项: options)
        }
    }

    private var 分组们: [分组] {
        func one(_ options: [选项]) -> [分组] { [分组(id: "all", 标题: nil, 选项: options)] }
        switch 上下文 {
        case let .视觉小说(_, condition, _):
            switch condition.field {
            case .language:
                return one(目录.languages.map { .init(id: $0.code, 标题: VNDB显示工具.语言名称($0.code, fallbackName: $0.name)) })
            case .platform:
                return one(目录.platforms.map { .init(id: $0.code, 标题: VNDB显示工具.平台名称($0.code, fallbackName: $0.name)) })
            case .tag:
                return one(目录.tags.map { .init(id: $0.code, 标题: Mac筛选摘要.标签名称($0)) })
            case .length:
                return one(Mac筛选摘要.篇幅.map { .init(id: String($0.id), 标题: $0.标题, 说明: $0.时长) })
            case .developmentStatus:
                return one((0...2).map { .init(id: String($0), 标题: developmentStatusTitle($0)) })
            case .releaseYear:
                let current = Calendar.current.component(.year, from: .now)
                return one(stride(from: current, through: 1985, by: -1).map { .init(id: String($0), 标题: 搜索发行年份显示文本($0)) })
            case .rating:
                return []
            }
        case let .扩展(scope, _, condition, _):
            let options: [VNDB筛选选项] = switch condition.field {
            case .birthday: Mac扩展筛选选项.生日月份
            case .role: scope == .character ? Mac扩展筛选选项.角色类型 : Mac扩展筛选选项.职位
            case .trait: 目录.traits
            case .releaseTime: [.init(code: "recent", name: String(localized: "最近发行")), .init(code: "upcoming", name: String(localized: "即将发行"))]
            case .releaseAttribute: [.init(code: "freeware", name: String(localized: "免费版本")), .init(code: "official", name: String(localized: "官方版本"))]
            case .language: 目录.languages
            case .platform: 目录.platforms
            case .type: Mac扩展筛选选项.会社类型
            }
            return one(options.map { .init(id: $0.code, 标题: Mac筛选摘要.扩展值名称(condition.field, $0.code, 目录: 目录)) })
        case let .作品(type, _, condition, _):
            func from(_ options: [作品浏览筛选.选项]) -> [分组] { one(options.map { .init(id: $0.值, 标题: $0.标题) }) }
            switch condition.field {
            case .标签:
                var groups = [分组(id: "genres", 标题: String(localized: "类型"), 选项: 作品浏览筛选.类型名称.map { .init(id: $0, 标题: AniList标签.显示名称($0)) })]
                for group in AniList标签.目录 {
                    groups.append(分组(id: group.分类, 标题: AniList标签.分类名称(group.分类), 选项: group.标签.map { .init(id: $0, 标题: AniList标签.显示名称($0)) }))
                }
                return groups
            case .格式: return from(作品浏览筛选.格式选项(for: type))
            case .状态: return from(作品浏览筛选.状态选项(for: type))
            case .季度: return from(作品浏览筛选.季度选项)
            case .地区: return from(作品浏览筛选.地区选项)
            case .时间, .评分: return []
            }
        }
    }

    private var 单选: Bool {
        if case let .作品(_, _, condition, _) = 上下文 { return condition.field.单选 }
        return false
    }

    private func 已选(_ value: String) -> Bool {
        switch 上下文 {
        case let .视觉小说(_, condition, _):
            switch condition.field {
            case .length, .developmentStatus, .releaseYear: return Int(value).map(condition.integerValues.contains) ?? false
            default: return condition.stringValues.contains(value)
            }
        case let .扩展(_, _, condition, _): return condition.stringValues.contains(value)
        case let .作品(_, _, condition, _): return condition.values.contains(value)
        }
    }

    private func 切换(_ value: String) {
        switch 上下文 {
        case let .视觉小说(_, condition, _):
            switch condition.field {
            case .length, .developmentStatus, .releaseYear:
                guard let number = Int(value) else { return }
                修改视觉小说 { $0.integerValues.formSymmetricDifference([number]) }
            default:
                修改视觉小说 { $0.stringValues.formSymmetricDifference([value]) }
            }
        case .扩展:
            修改扩展 { $0.stringValues.formSymmetricDifference([value]) }
        case let .作品(_, _, condition, _):
            if condition.field.单选 {
                修改作品 { $0.values = $0.values.contains(value) ? [] : [value] }
            } else {
                修改作品 { $0.values.formSymmetricDifference([value]) }
            }
        }
    }

    private func 修改视觉小说(_ change: (inout 视觉小说筛选条件) -> Void) {
        guard case .视觉小说(let rule, var condition, let isNew) = 上下文 else { return }
        change(&condition)
        上下文 = .视觉小说(规则: rule, 条件: condition, 新建: isNew)
    }

    private func 修改扩展(_ change: (inout 搜索扩展筛选条件) -> Void) {
        guard case .扩展(let scope, let rule, var condition, let isNew) = 上下文 else { return }
        change(&condition)
        上下文 = .扩展(范围: scope, 规则: rule, 条件: condition, 新建: isNew)
    }

    private func 修改作品(_ change: (inout 作品筛选条件) -> Void) {
        guard case .作品(let type, let rule, var condition, let isNew) = 上下文 else { return }
        change(&condition)
        上下文 = .作品(类型: type, 规则: rule, 条件: condition, 新建: isNew)
    }

    // MARK: 评分与年份

    /// 评分范围：最低、最高各一个滑块（1.0–10.0，按 0.5 调整），拉到两端表示不限
    private func 评分编辑(最低: Int?, 最高: Int?, 说明: String? = nil, 设置: @escaping (Int?, Int?) -> Void) -> some View {
        let minimum = Double(min(max(最低 ?? 10, 10), 100))
        let maximum = Double(min(max(最高 ?? 100, Int(minimum)), 100))
        return Form {
            Section {
                LabeledContent("评分范围") {
                    Text(verbatim: String(format: "%.1f–%.1f", minimum / 10, maximum / 10))
                        .monospacedDigit()
                }
                Slider(value: Binding(get: { minimum }, set: { value in
                    let low = Int(value)
                    设置(low == 10 ? nil : low, max(Int(maximum), low) == 100 ? nil : max(Int(maximum), low))
                }), in: 10...100, step: 5) {
                    Text("最低评分")
                }
                Slider(value: Binding(get: { maximum }, set: { value in
                    let high = Int(value)
                    设置(min(Int(minimum), high) == 10 ? nil : min(Int(minimum), high), high == 100 ? nil : high)
                }), in: 10...100, step: 5) {
                    Text("最高评分")
                }
            } footer: {
                if let 说明 { Text(verbatim: 说明) }
            }
        }
        .formStyle(.grouped)
    }

    private static let 年份: [Int] = Array((1960...(Calendar.current.component(.year, from: .now) + 2)).reversed())

    private func 年份编辑(_ condition: 作品筛选条件, 类型: 作品类型) -> some View {
        Form {
            Section {
                Picker("从", selection: Binding(get: { condition.minimum }, set: { value in
                    修改作品 { c in
                        c.minimum = value
                        if let value, let maximum = c.maximum, maximum < value { c.maximum = value }
                    }
                })) {
                    Text("不限").tag(Int?.none)
                    ForEach(Self.年份, id: \.self) { Text(verbatim: String($0)).tag(Optional($0)) }
                }
                Picker("到", selection: Binding(get: { condition.maximum }, set: { value in
                    修改作品 { c in
                        c.maximum = value
                        if let value, let minimum = c.minimum, minimum > value { c.minimum = value }
                    }
                })) {
                    Text("不限").tag(Int?.none)
                    ForEach(Self.年份, id: \.self) { Text(verbatim: String($0)).tag(Optional($0)) }
                }
            } footer: {
                Text(类型 == .anime ? "按开始放送的年份筛选。" : "按开始连载的年份筛选。")
            }
        }
        .formStyle(.grouped)
    }
}
