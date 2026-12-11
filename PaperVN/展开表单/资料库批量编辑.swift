import SwiftUI

/// 资料库多选后的“编辑”：排版与单部作品的编辑页一致。各项从所选作品的现有值开始，不一样时显示“混合”；只有改过的项目会写进每一部作品（见 `资料库批量更改`）。
/// 保存时走回退的写入流程：视觉小说逐部写入VNDB，其他作品先改资料库，再由 PaperVN Sync 推送到已登录的平台；
/// 整批在“最近更改”里合成一条，可以一次回退。
struct 资料库批量编辑页面: View {
    let entries: [本地资料库条目]
    let 类型: 作品类型
    let vndbToken: String
    /// 保存完成（包括部分失败）后调用，资料库退出多选。
    let onSaved: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage(App设置键.autoFillStartDate) private var autoFillStartDate = true
    @AppStorage(App设置键.autoFillFinishDate) private var autoFillFinishDate = true
    private var 仓鼠模式: 赛博仓鼠模式状态

    /// 每一项都从所选作品的现有值开始：都一样时显示这个值，不一样时显示“混合”。只有改过的项目会写进作品。
    @State private var 状态: 资料库状态?
    /// 0–10，0 为无评分；nil 为混合。
    @State private var 评分: Int?
    @State private var 开始日期: 日期值
    @State private var 完成日期: 日期值
    @State private var 进度 = 资料库批量更改.数量更改()
    @State private var 已下载 = 资料库批量更改.数量更改()
    private let 原来: (状态: 资料库状态?, 评分: Int?, 开始日期: 日期值, 完成日期: 日期值)
    /// 所选作品都一样时的总话数、看到第几话、已下载几话；不一样时为 nil。
    private let 共同总数: Int?
    private let 共同进度: Int?
    private let 共同已下载: Int?
    @State private var isSaving = false
    @State private var showDiscardAlert = false
    @State private var showManyConfirmation = false
    @State private var 失败: [(标题: String, 原因: String)] = []

    /// 一次更改的作品超过这个数量时，保存前先确认。
    private static let 确认数量 = 20

    enum 日期值: Equatable {
        case 混合
        case 无
        case 日期(Date)
    }

    init(entries: [本地资料库条目], 类型: 作品类型, vndbToken: String, onSaved: @escaping @MainActor () -> Void) {
        self.entries = entries
        self.类型 = 类型
        self.vndbToken = vndbToken
        self.onSaved = onSaved
        仓鼠模式 = 赛博仓鼠模式状态(类型)

        /// 所选作品的这一项是否都一样，一样时取这个值。
        func 共同<T: Equatable>(_ values: [T]) -> (相同: Bool, 值: T?) {
            guard let first = values.first else { return (true, nil) }
            return values.allSatisfy { $0 == first } ? (true, first) : (false, nil)
        }
        func 日期(_ values: [String?]) -> 日期值 {
            let result = 共同(values)
            guard result.相同 else { return .混合 }
            guard let text = result.值 ?? nil, let date = Self.日期格式.date(from: String(text.prefix(10))) else { return .无 }
            return .日期(date)
        }
        let status: 资料库状态? = 共同(entries.map(\.状态)).值 ?? nil
        let rating: Int? = 共同(entries.map { Int((Double($0.评分 ?? 0) / 10).rounded()) }).值
        共同总数 = 共同(entries.map(\.总数)).值 ?? nil
        共同进度 = 共同(entries.map { $0.进度 ?? 0 }).值
        共同已下载 = 共同(entries.map { $0.持有?.话?.数量 ?? 0 }).值
        原来 = (status, rating, 日期(entries.map(\.开始日期)), 日期(entries.map(\.完成日期)))
        _状态 = State(initialValue: status)
        _评分 = State(initialValue: rating)
        _开始日期 = State(initialValue: 原来.开始日期)
        _完成日期 = State(initialValue: 原来.完成日期)
    }

    private static let 日期格式: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// 和原来不同的项目才写进作品。
    private var 更改: 资料库批量更改 {
        func 日期更改(_ value: 日期值, _ old: 日期值) -> 资料库批量更改.日期更改 {
            guard value != old else { return .不更改 }
            switch value {
            case .混合: return .不更改
            case .无: return .清除
            case let .日期(date): return .设为(date)
            }
        }
        var change = 资料库批量更改()
        if 状态 != 原来.状态 { change.状态 = 状态 }
        if 评分 != 原来.评分 { change.评分 = 评分 }
        change.开始日期 = 日期更改(开始日期, 原来.开始日期)
        change.完成日期 = 日期更改(完成日期, 原来.完成日期)
        if 进度.有更改 { change.进度 = 进度 }
        if 已下载.有更改 { change.已下载 = 已下载 }
        return change
    }

    private var 日期标题: LocalizedStringKey {
        switch 类型 {
        case .anime: "观看日期"
        case .visualNovel: "游玩日期"
        case .manga, .lightNovel: "阅读日期"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                statusSection
                if 类型 != .visualNovel {
                    progressSection
                }
                ratingSection
                datesSection
            }
            .navigationTitle(Text("编辑\(entries.count)部作品"))
            .平台内联导航标题()
            .平台柔和滚动边缘(for: .top)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if 更改.有更改 { showDiscardAlert = true } else { dismiss() }
                    } label: {
                        Label("关闭", systemImage: "xmark")
                    }
                    .disabled(isSaving)
                    .放弃更改确认(
                        isPresented: $showDiscardAlert,
                        message: 类型 == .visualNovel
                            ? "尚未保存的状态、评分或日期将会丢失。"
                            : "尚未保存的状态、进度、评分或日期将会丢失。",
                        保存: 请求保存,
                        放弃: { dismiss() }
                    )
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: 请求保存) {
                        if isSaving {
                            ProgressView()
                                .controlSize(.regular)
                                .tint(.gray)
                                .frame(width: 22, height: 22)
                        } else {
                            Label("保存更改", systemImage: "checkmark")
                        }
                    }
                    .液态玻璃醒目按钮(in: Circle())
                    .tint(.blue)
                    .accessibilityLabel("保存更改")
                    .disabled(isSaving || !更改.有更改)
                }
            }
        }
        .interactiveDismissDisabled(更改.有更改 || isSaving)
        .alert("要更改\(entries.count)部作品吗？", isPresented: $showManyConfirmation) {
            Button("保存更改") { Task { await save() } }
            Button("取消", role: .cancel) {}
        }
        .alert(
            "部分作品无法保存",
            isPresented: Binding(get: { !失败.isEmpty }, set: { if !$0 { 失败 = [] } })
        ) {
            Button("好") {
                失败 = []
                dismiss()
            }
        } message: {
            Text(verbatim: 失败.map { "\($0.标题)：\($0.原因)" }.joined(separator: "\n"))
        }
    }

    /// 一次更改的作品多时先确认，再保存。
    private func 请求保存() {
        if entries.count > Self.确认数量 { showManyConfirmation = true } else { Task { await save() } }
    }

    // MARK: 分组（排版与单部作品的编辑页一致）

    /// 分组标题：这一组改过时右边显示“复原”，回到所选作品原来的值（不一样的仍为“混合”）。
    private func 分组标题(_ title: LocalizedStringKey, 已更改: Bool, 复原: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            if 已更改 {
                Button("复原") {
                    withAnimation(.snappy) { 复原() }
                }
                .buttonStyle(.borderless)
                .textCase(nil)
                .transition(.opacity)
            }
        }
        .animation(.snappy, value: 已更改)
    }

    private var statusSection: some View {
        Section {
            // 状态不一样时没有勾选
            Picker("状态", selection: $状态) {
                ForEach(资料库状态.allCases) { status in
                    Label(status.localizedTitle(for: 类型), systemImage: status.用户列表筛选.symbolName)
                        .tag(Optional(status))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            分组标题("状态", 已更改: 状态 != 原来.状态) { 状态 = 原来.状态 }
        } footer: {
            if 状态 == .completed, 状态 != 原来.状态, 类型 != .visualNovel {
                Text("改为“\(资料库状态.completed.localizedTitle(for: 类型))”后，进度将设为总话数。")
            }
        }
    }

    private var ratingSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("评分", systemImage: "star")
                    Spacer()
                    Group {
                        if let 评分 {
                            Text(verbatim: 评分 == 0 ? String(localized: "无") : "\(评分)")
                                .foregroundStyle(评分 == 0 ? Color.secondary : Color.blue)
                        } else {
                            Text("混合")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.headline.monospacedDigit())
                }

                HStack(spacing: 4) {
                    ForEach(0...10, id: \.self) { value in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(value == 评分 ? Color.blue : Color.secondary.opacity(0.12))
                            .overlay {
                                Text(verbatim: value == 0 ? "–" : "\(value)")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(value == 评分 ? Color.white : Color.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 30)
                    }
                }
                .contentShape(Rectangle())
                .overlay {
                    GeometryReader { proxy in
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        let width = proxy.size.width
                                        guard width > 0 else { return }
                                        let normalized = min(max(value.location.x / width, 0), 0.999_999)
                                        let rating = min(Int(normalized * 11), 10)
                                        if rating != 评分 { withAnimation(.snappy) { 评分 = rating } }
                                    }
                            )
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("我的评分")
                .accessibilityValue(评分.map { $0 == 0 ? String(localized: "无") : "\($0)" } ?? String(localized: "混合"))
                .sensoryFeedback(.selection, trigger: 评分)
                .accessibilityAdjustableAction { direction in
                    let current = 评分 ?? 0
                    switch direction {
                    case .increment: 评分 = min(current + 1, 10)
                    case .decrement: 评分 = max(current - 1, 0)
                    @unknown default: break
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            分组标题("评分", 已更改: 评分 != 原来.评分) { 评分 = 原来.评分 }
        }
    }

    private var datesSection: some View {
        Section {
            日期行(标题: "开始日期", systemImage: "calendar.badge.clock", 值: $开始日期)
            日期行(标题: "结束日期", systemImage: "calendar.badge.checkmark", 值: $完成日期)
        } header: {
            分组标题(日期标题, 已更改: 开始日期 != 原来.开始日期 || 完成日期 != 原来.完成日期) {
                开始日期 = 原来.开始日期
                完成日期 = 原来.完成日期
            }
        }
    }

    private func 日期行(标题: LocalizedStringKey, systemImage: String, 值 value: Binding<日期值>) -> some View {
        HStack(spacing: 12) {
            Label(标题, systemImage: systemImage)
            Spacer(minLength: 8)

            switch value.wrappedValue {
            case let .日期(current):
                DatePicker(
                    标题,
                    selection: Binding(get: { current }, set: { value.wrappedValue = .日期($0) }),
                    displayedComponents: .date
                )
                .datePickerStyle(.compact)
                .labelsHidden()

                Button {
                    value.wrappedValue = .无
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .tint(Color.secondary)
                .accessibilityLabel("清除日期")
            case .混合:
                // 各部作品的日期不一样：轻点改为同一天
                Button {
                    value.wrappedValue = .日期(Calendar.current.startOfDay(for: Date()))
                } label: {
                    Text("混合")
                }
                .buttonStyle(.borderless)
                .tint(Color.secondary)
                .accessibilityHint(Text("操作.添加日期"))

                Button {
                    value.wrappedValue = .无
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .tint(Color.secondary)
                .accessibilityLabel("清除日期")
            case .无:
                Button("操作.添加日期") {
                    value.wrappedValue = .日期(Calendar.current.startOfDay(for: Date()))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.blue)
            }
        }
        .frame(height: 34)
    }

    private var progressSection: some View {
        Section {
            数量行(
                标题: 类型 == .anime ? "已观看话数" : "已阅读话数",
                systemImage: 类型 == .anime ? "play.rectangle" : "book",
                更改: $进度,
                共同值: 共同进度,
                全部标题: 类型 == .anime ? "全部标记为已观看" : "全部标记为已阅读",
                全部图标: "checkmark.circle",
                清空标题: 类型 == .anime ? "全部标记为未观看" : "全部标记为未阅读"
            )
            // 赛博仓鼠模式：已下载的话，只有动画记录
            if 仓鼠模式.已启用 {
                数量行(
                    标题: "动画已下载话数",
                    systemImage: "internaldrive",
                    更改: $已下载,
                    共同值: 共同已下载,
                    全部标题: "全部标记为已下载",
                    全部图标: "internaldrive",
                    清空标题: "全部标记为未下载"
                )
            }
        } header: {
            分组标题("进度", 已更改: 进度.有更改 || 已下载.有更改) {
                进度 = .init()
                已下载 = .init()
            }
        }
    }

    /// 一行显示数值和加减按钮；轻点数值弹出菜单，可以全部标记为已看完（已下载）或未看（未下载）。
    private func 数量行(
        标题: LocalizedStringKey,
        systemImage: String,
        更改 change: Binding<资料库批量更改.数量更改>,
        共同值: Int?,
        全部标题: LocalizedStringKey,
        全部图标: String,
        清空标题: LocalizedStringKey
    ) -> some View {
        let value = change.wrappedValue
        // 图标和标题放在 Stepper 外面（LabeledContent 的标签），和单部作品的编辑页一样，各行文字才能对齐；Stepper 只显示加减按钮
        return LabeledContent {
            HStack {
                Menu {
                    Button(全部标题, systemImage: 全部图标) {
                        withAnimation(.snappy) { change.wrappedValue = .init(基准: .全部) }
                    }
                    Button(清空标题, systemImage: "circle") {
                        withAnimation(.snappy) { change.wrappedValue = .init(基准: .清空) }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(verbatim: 数量文本(value, 共同值: 共同值))
                            .font(.headline.monospacedDigit())
                            .contentTransition(.numericText())
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(value.有更改 ? Color.blue : Color.secondary)
                }
                .buttonStyle(.borderless)
                Stepper(标题) {
                    withAnimation(.snappy) { change.wrappedValue.偏移 += 1 }
                } onDecrement: {
                    withAnimation(.snappy) { change.wrappedValue.偏移 -= 1 }
                }
                .labelsHidden()
                .fixedSize()
            }
        } label: {
            Label(标题, systemImage: systemImage)
        }
        .sensoryFeedback(.selection, trigger: value)
    }

    /// 都一样时显示结果（“5/12”）；不一样时显示“混合”，加减过显示“混合+1”这样的变化。
    private func 数量文本(_ change: 资料库批量更改.数量更改, 共同值: Int?) -> String {
        let base: Int?
        switch change.基准 {
        case .原值: base = 共同值
        case .清空: base = 0
        case .全部: base = 共同总数
        }
        let total = 共同总数.map { "/\($0)" } ?? ""
        if let base {
            return "\(min(max(base + change.偏移, 0), 共同总数 ?? Int.max))" + total
        }
        let name = change.基准 == .全部 ? String(localized: "全部") : String(localized: "混合")
        switch change.偏移 {
        case 0: return name
        case 1...: return "\(name)+\(change.偏移)"
        default: return "\(name)−\(-change.偏移)"
        }
    }

    // MARK: 保存

    @MainActor
    private func save() async {
        guard !isSaving, 更改.有更改 else { return }
        isSaving = true
        defer { isSaving = false }
        let library = 本地资料库.shared
        var targets: [String: 本地资料库条目?] = [:]
        for entry in entries {
            let current = library.条目(id: entry.id) ?? entry
            let updated = 更改.应用(到: current, 自动填写开始日期: autoFillStartDate, 自动填写结束日期: autoFillFinishDate)
            if !资料库差异项.用户记录相同(current, updated) {
                targets[current.id] = updated
            } else if updated.持有 != current.持有 {
                // 只改了下载记录：只写进资料库，不推送到平台，也不算一次更改
                library.更新(updated, 记为更改: false)
            }
        }
        if !targets.isEmpty {
            let result = await 资料库更改记录.shared.应用(targets, 原因: .手动编辑, vndbToken: vndbToken)
            onSaved()
            if !result.失败.isEmpty {
                失败 = result.失败
                return
            }
        } else {
            onSaved()
        }
        dismiss()
    }
}

#Preview("批量编辑") {
    资料库批量编辑页面(entries: [], 类型: .anime, vndbToken: "") {}
}
