import SwiftUI

/// PaperVN Sync 遇到需要用户决定的情况时的处理页面（作品数量减少、选择导入方式、检查更改、确认同步）。
/// 步骤与 iOS 的 同步待处理页面 相同；Mac 上是一张助理式的表单：内容在上，底部左边“停止同步”，右边“稍后”“上一步”“继续”。
/// 关闭只是稍后再处理；“停止同步”才会丢弃这次读到的数据。
struct Mac同步待处理页面: View {
    @ObservedObject private var sync = PaperVNSync中心.shared
    @Environment(\.dismiss) private var dismiss
    @State private var 确认停止 = false

    private enum 阶段 { case 资料库减少, 导入方式, 检查更改, 确认 }

    private func 当前阶段(_ session: 同步会话) -> 阶段 {
        if session.需要确认推送 && !session.已确认推送 { return .确认 }
        if session.冲突已生成 && !session.冲突.isEmpty { return .检查更改 }
        if session.需要选择导入方式 && session.导入方式 == nil { return .导入方式 }
        return .资料库减少
    }

    var body: some View {
        Group {
            if let session = sync.待处理 {
                switch 当前阶段(session) {
                case .资料库减少: Mac资料库减少步骤(session: session, 停止: { 确认停止 = true })
                case .导入方式: Mac导入方式步骤(session: session, 停止: { 确认停止 = true })
                case .检查更改: Mac检查更改步骤(session: session, 停止: { 确认停止 = true })
                case .确认: Mac确认同步步骤(session: session, 停止: { 确认停止 = true })
                }
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .id(sync.上一步.count)
        .frame(width: 620, height: 640)
        .confirmationDialog("要停止同步吗？", isPresented: $确认停止, titleVisibility: .visible) {
            Button("停止同步", role: .destructive) { sync.取消待处理() }
        } message: {
            Text("资料库和各平台都不会被更改。下次同步时会再次检查。")
        }
    }
}

// MARK: - 共用框架

/// 每一步：上面是标题与说明，中间是表单，底部是按钮。
private struct Mac同步步骤<Content: View, More: View>: View {
    let 标题: LocalizedStringKey
    let 说明: String
    let session: 同步会话
    let 主按钮标题: String
    var 主按钮可用 = true
    let 停止: () -> Void
    let 主操作: () -> Void
    @ViewBuilder let 更多: () -> More
    @ViewBuilder let content: () -> Content

    @ObservedObject private var sync = PaperVNSync中心.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(标题).font(.title2.bold())
                            Spacer()
                            Text("第\(sync.上一步.count + 1)步")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Text(verbatim: 说明)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !session.读取失败.isEmpty {
                    Section("未能同步") {
                        ForEach(session.读取失败.keys.sorted { $0.rawValue < $1.rawValue }, id: \.self) { platform in
                            LabeledContent {
                                Text(verbatim: session.读取失败[platform] ?? "")
                                    .foregroundStyle(.secondary)
                            } label: {
                                Label {
                                    Text(verbatim: platform.localizedTitle)
                                } icon: {
                                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                                }
                            }
                        }
                        Button("重试") { sync.重试() }
                    }
                }
                content()
            }
            .formStyle(.grouped)

            Divider()
            HStack(spacing: 10) {
                Button("停止同步…", role: .destructive, action: 停止)
                更多()
                Spacer()
                Button("稍后") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if !sync.上一步.isEmpty {
                    Button("上一步") { sync.返回上一步() }
                }
                Button(主按钮标题, action: 主操作)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!主按钮可用)
            }
            .padding(14)
        }
    }
}

extension Mac同步步骤 where More == EmptyView {
    init(
        _ 标题: LocalizedStringKey, 说明: String, session: 同步会话, 主按钮标题: String, 主按钮可用: Bool = true,
        停止: @escaping () -> Void, 主操作: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            标题: 标题, 说明: 说明, session: session, 主按钮标题: 主按钮标题, 主按钮可用: 主按钮可用,
            停止: 停止, 主操作: 主操作, 更多: { EmptyView() }, content: content
        )
    }
}

// MARK: - 作品数量减少

private struct Mac资料库减少步骤: View {
    let session: 同步会话
    let 停止: () -> Void
    @ObservedObject private var sync = PaperVNSync中心.shared

    var body: some View {
        Mac同步步骤(
            "作品数量减少",
            说明: String(localized: "\(session.减少提示.map(\.平台.localizedTitle).顿号并列)上的作品比上次同步时少了很多。"),
            session: session,
            主按钮标题: String(localized: "继续"),
            主按钮可用: session.减少提示.allSatisfy { session.减少处理[$0.平台] != nil },
            停止: 停止,
            主操作: { sync.确认减少处理() }
        ) {
            ForEach(session.减少提示) { prompt in
                Section {
                    LabeledContent("上次同步", value: prompt.上次数量.formatted())
                    LabeledContent("当前", value: prompt.现在数量.formatted())
                    Picker("", selection: Binding(
                        get: { session.减少处理[prompt.平台] },
                        set: { if let value = $0 { sync.选择减少处理(value, for: prompt.平台) } }
                    )) {
                        Text("保留并重新上传到\(prompt.平台.localizedTitle)").tag(Optional(减少处理.保留并重新上传))
                        Text("从资料库中删除").tag(Optional(减少处理.同样删除))
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                } header: {
                    Text(verbatim: "\(prompt.平台.localizedTitle)（\(prompt.账户名称)）")
                }
            }
        }
    }
}

// MARK: - 导入方式

private struct Mac导入方式步骤: View {
    let session: 同步会话
    let 停止: () -> Void
    @ObservedObject private var sync = PaperVNSync中心.shared

    private enum 方式: Hashable { case 合并, 覆盖, 分别保留 }
    @State private var 方式选择: 方式 = .合并
    @State private var 来源选择: 同步来源?

    private var 已选来源: 同步来源? { 来源选择 ?? session.来源概况.first?.来源 }

    var body: some View {
        Mac同步步骤(
            "选择导入方式",
            说明: String(localized: "这些资料库的内容不同，选择导入方式。"),
            session: session,
            主按钮标题: String(localized: "继续"),
            主按钮可用: 方式选择 == .合并 || 已选来源 != nil,
            停止: 停止,
            主操作: 继续
        ) {
            Section {
                Picker("", selection: $方式选择) {
                    Text("合并").tag(方式.合并)
                    Text("覆盖资料库").tag(方式.覆盖)
                    Text("分别保留").tag(方式.分别保留)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if 方式选择 != .合并 {
                    Picker("资料库", selection: Binding(get: { 已选来源 }, set: { 来源选择 = $0 })) {
                        ForEach(session.来源概况) { summary in
                            Text(verbatim: summary.来源.资料库名称).tag(Optional(summary.来源))
                        }
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(方式说明)
                    if 方式选择 != .合并, 已选来源 == .平台(.annict) {
                        Text("同步Annict动画，漫画与轻小说仍然合并。")
                    }
                }
                .foregroundStyle(.secondary)
            }

            Section("参与导入的资料库") {
                ForEach(session.来源概况) { summary in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(verbatim: summary.来源.名称)
                            if let name = summary.账户名称 {
                                Text(verbatim: name).foregroundStyle(.secondary)
                            }
                        }
                        Text(verbatim: 作品类型.allCases.compactMap { type in summary.数量[type].map { "\(type.localizedTitle)\($0)" } }.joined(separator: "・"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        if summary.账户已更换 {
                            Label("与上次同步的账户不一致", systemImage: "person.crop.circle.badge.exclamationmark")
                                .font(.callout)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
    }

    private var 方式说明: LocalizedStringKey {
        switch 方式选择 {
        case .合并: "保留所有资料库中的作品，并手动确认冲突内容。"
        case .覆盖: session.仅导入.isEmpty
            ? "所有平台的资料库将被所选资料库覆盖。"
            : "所有平台的资料库将被所选资料库覆盖。“仅导入”的平台不会被更改。"
        case .分别保留: "资料库将显示所选的内容。其他作品会被保留在原来的平台上，并在资料库中隐藏。你可以稍后在“同步任务”中显示这些作品。"
        }
    }

    private func 继续() {
        switch 方式选择 {
        case .合并: sync.选择导入方式(.合并)
        case .覆盖: if let source = 已选来源 { sync.选择导入方式(.为准(source)) }
        case .分别保留: if let source = 已选来源 { sync.选择导入方式(.分别保留(source)) }
        }
    }
}

// MARK: - 检查更改

private struct Mac检查更改步骤: View {
    let session: 同步会话
    let 停止: () -> Void
    @ObservedObject private var sync = PaperVNSync中心.shared
    @作品列表标题偏好读取 private var 标题偏好

    private var 未选择数: Int { session.冲突.filter { $0.选择 == nil }.count }

    private var 来源: [同步来源] {
        var values: [同步来源] = []
        for conflict in session.冲突 {
            for version in conflict.版本 where !values.contains(version.来源) { values.append(version.来源) }
        }
        return values
    }

    var body: some View {
        Mac同步步骤(
            标题: "检查更改",
            说明: String(localized: "有\(session.冲突.count)项更改需要确认。"),
            session: session,
            主按钮标题: 未选择数 > 0 ? String(localized: "还有\(未选择数)个项目未选择") : String(localized: "继续"),
            主按钮可用: 未选择数 == 0,
            停止: 停止,
            主操作: { sync.确认冲突() },
            更多: {
                Menu("全部使用") {
                    ForEach(来源, id: \.self) { source in
                        Button { sync.全部选择(source) } label: { Text("全部使用\(source.资料库名称)") }
                    }
                }
                .fixedSize()
            }
        ) {
            let external = session.冲突.filter { $0.种类 == .外部更改 }
            let different = session.冲突.filter { $0.种类 == .记录不同 }
            if !external.isEmpty {
                Section {
                    ForEach(external) { 冲突行($0) }
                } header: {
                    Text("其他平台上的更改")
                } footer: {
                    Text("这些更改似乎不是通过PaperVN进行的。选择要保留的记录，所选的记录会同步到其他平台。")
                        .foregroundStyle(.secondary)
                }
            }
            if !different.isEmpty {
                Section {
                    ForEach(different) { 冲突行($0) }
                } header: {
                    Text("记录不同")
                } footer: {
                    Text("这些作品在不同的地方被改成了不同的记录。为每部作品选择要保留的记录。")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// 一部作品：封面与标题，右边用弹出菜单选择保留哪个记录
    private func 冲突行(_ conflict: 条目冲突) -> some View {
        LabeledContent {
            Picker("", selection: Binding(
                get: { conflict.选择 },
                set: { if let source = $0 { sync.选择冲突版本(source, for: conflict.键) } }
            )) {
                if conflict.选择 == nil { Text("选取…").tag(同步来源?.none) }
                ForEach(conflict.版本) { version in
                    Text(verbatim: "\(version.来源.名称)：\(版本说明(version, conflict))").tag(Optional(version.来源))
                }
            }
            .labelsHidden()
            .fixedSize()
        } label: {
            HStack(spacing: 10) {
                Mac网络图片(conflict.封面地址)
                    .frame(width: 30, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: Mac圆角.小封面, style: .continuous))
                Mac标题文本(标题偏好.主标题(conflict.多语言标题, 默认: conflict.标题), 基础大小: 15)
                    .lineLimit(2)
            }
        }
    }

    private func 版本说明(_ version: 同步版本, _ conflict: 条目冲突) -> String {
        guard let value = version.快照 else {
            return version.来源 == .本地 ? String(localized: "不在资料库中") : String(localized: "已删除")
        }
        let type = conflict.类型
        let ability = version.来源.能力
        var parts = [value.状态.localizedTitle(for: type)]
        if ability.支持进度 {
            let progress = value.进度 ?? 0
            parts.append(type == .anime
                ? String(localized: "动画第几话", defaultValue: "第\(progress)话")
                : String(localized: "第\(progress)话"))
        }
        if ability.评分步长 != nil {
            parts.append(value.评分.map { String(localized: "\(String(format: "%.1f", Double($0) / 10))分") } ?? String(localized: "未评分"))
        }
        return parts.joined(separator: "・")
    }
}

// MARK: - 确认同步

private struct Mac确认同步步骤: View {
    let session: 同步会话
    let 停止: () -> Void
    @ObservedObject private var sync = PaperVNSync中心.shared

    private var 平台: [资料库平台] {
        session.平台.keys.filter(session.可导出).sorted { $0.rawValue < $1.rawValue }
    }

    private var 可以同步: Bool { !session.需要选择修改时间来源 || session.修改时间来源 != nil }

    var body: some View {
        Mac同步步骤(
            "确认同步",
            说明: String(localized: "确认以同步动画、漫画与轻小说。同步后，仍可以在“资料库”设置的“更改记录”中回退。"),
            session: session,
            主按钮标题: 可以同步 ? String(localized: "同步") : String(localized: "请选择“最近更改”的依据"),
            主按钮可用: 可以同步,
            停止: 停止,
            主操作: { sync.确认推送() }
        ) {
            if session.需要选择修改时间来源 {
                Section {
                    Picker("", selection: Binding(
                        get: { session.修改时间来源 },
                        set: { if let value = $0 { sync.选择修改时间来源(value) } }
                    )) {
                        ForEach(session.可选修改时间来源, id: \.self) { platform in
                            Text(verbatim: platform.localizedTitle).tag(Optional(platform))
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                } header: {
                    Text("“最近更改”的依据")
                } footer: {
                    Text("资料库按“最近更改”排序时，使用所选平台上的更改时间。").foregroundStyle(.secondary)
                }
            }
            Section {
                let changes = 资料库变化
                更改行(名称: 同步来源.本地名称, 账户: nil,
                    项目: [("添加", changes.added), ("更改", changes.modified), ("删除", changes.removed), ("隐藏", session.新隐藏.count)],
                    注意: [])
                ForEach(平台, id: \.self) { platform in
                    let operations = session.推送.filter { $0.平台 == platform }
                    更改行(
                        名称: platform.localizedTitle, 账户: session.平台[platform]?.账户名称,
                        项目: [
                            ("添加", operations.filter { $0.种类 == .新增 }.count),
                            ("更改", operations.filter { $0.种类 == .修改 }.count),
                            ("删除", operations.filter { $0.种类 == .删除 }.count),
                        ],
                        注意: [
                            ("缺失", session.未匹配[platform]?.count ?? 0),
                            ("无法删除", session.无法删除[platform]?.count ?? 0),
                        ]
                    )
                }
            }
        }
    }

    private var 资料库变化: (added: Int, modified: Int, removed: Int) {
        let before = session.本地.filter { session.新隐藏[$0.key] == nil }
        let after = 同步合并.新资料库(session)
        let added = after.keys.filter { before[$0] == nil }.count
        let removed = before.keys.filter { after[$0] == nil }.count
        let modified = after.filter { key, entry in
            guard let old = before[key] else { return false }
            return 同步合并.快照(old) != 同步合并.快照(entry)
        }.count
        return (added, modified, removed)
    }

    private func 更改行(名称: String, 账户: String?, 项目: [(LocalizedStringKey, Int)], 注意: [(LocalizedStringKey, Int)]) -> some View {
        let items = 项目.filter { $0.1 > 0 }
        let warnings = 注意.filter { $0.1 > 0 }
        return LabeledContent {
            VStack(alignment: .trailing, spacing: 2) {
                if items.isEmpty && warnings.isEmpty { Text("没有更改").foregroundStyle(.secondary) }
                if !items.isEmpty { 数量(items).foregroundStyle(.secondary) }
                if !warnings.isEmpty { 数量(warnings).foregroundStyle(.orange) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: 名称)
                if let 账户, !账户.isEmpty { Text(verbatim: 账户).foregroundStyle(.secondary) }
            }
        }
    }

    private func 数量(_ values: [(LocalizedStringKey, Int)]) -> some View {
        HStack(spacing: 12) {
            ForEach(values.indices, id: \.self) { index in
                HStack(spacing: 4) {
                    Text(values[index].0)
                    Text(verbatim: values[index].1.formatted()).fontWeight(.semibold).monospacedDigit()
                }
            }
        }
    }
}

/// 根视图上挂这个修饰器：PaperVN Sync 需要确认时弹出处理页面（和 iOS 的 同步待处理弹出 相同）。
struct Mac同步待处理弹出: ViewModifier {
    @ObservedObject private var sync = PaperVNSync中心.shared

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(
                get: { sync.显示待处理 && sync.待处理 != nil && !开屏弹窗状态.shared.进行中 },
                set: { if !$0 { sync.显示待处理 = false } }
            )) {
                Mac同步待处理页面()
            }
    }
}
