import SwiftUI

private struct 作品编辑草稿: Equatable {
    var 状态: 资料库状态
    /// 0–10，0 表示没有评分。
    var 评分: Int
    var 进度: Int
    /// 漫画与轻小说的已读卷数。
    var 卷数: Int
    var 开始日期: Date?
    var 完成日期: Date?
    /// 赛博仓鼠模式：已有哪些资源。
    var 持有 = 资源持有记录()
}

/// 动画、漫画与轻小说的资料库编辑页面。排版和交互与视觉小说的 `资料库编辑页面` 一致：
/// 编辑完成后统一存储，关闭时有未存储的更改会先询问；状态改为观看中、已观看时按设置自动填写日期。
struct 作品资料库编辑页面: View {
    let entry: 本地资料库条目
    let title: 标题工具.标题结果

    @Environment(\.dismiss) private var dismiss
    @AppStorage(App设置键.autoFillStartDate) private var autoFillStartDate = true
    @AppStorage(App设置键.autoFillFinishDate) private var autoFillFinishDate = true

    @State private var draft: 作品编辑草稿
    @State private var 特别篇草稿 = 特别篇进度草稿()
    @State private var 格子模式 = 进度格子模式.进度
    @State private var originalDraft: 作品编辑草稿
    @State private var showDiscardAlert = false
    @State private var showDateCorrectionAlert = false
    @State private var hasHandledDateCorrection = false
    @State private var hasManuallyModifiedDate = false
    @State private var automaticallyFilledStarted = false
    @State private var automaticallyFilledFinished = false
    @State private var isSaving = false
    @State private var saveError: String?
    /// 手动输入话数或卷数，适合几百话的作品。
    @State private var 正在输入: 进度项?
    @State private var progressInput = ""
    /// 手指正在进度格子上连续滑动选择：列表停止滚动，也不当作下拉关闭。
    @State private var 格子拖动中 = false

    private var 仓鼠模式: 赛博仓鼠模式状态
    private enum 进度项 {
        case 话数
        case 卷数
    }

    init(entry: 本地资料库条目, title: 标题工具.标题结果) {
        self.entry = entry
        self.title = title
        仓鼠模式 = 赛博仓鼠模式状态(entry.类型)
        let initial = 作品编辑草稿(
            状态: entry.状态 ?? .planning,
            评分: Int((Double(entry.评分 ?? 0) / 10).rounded()),
            进度: entry.进度 ?? 0,
            卷数: entry.卷数 ?? 0,
            开始日期: Self.date(from: entry.开始日期),
            完成日期: Self.date(from: entry.完成日期),
            持有: entry.持有 ?? 资源持有记录()
        )
        _draft = State(initialValue: initial)
        _originalDraft = State(initialValue: initial)
    }

    private var hasChanges: Bool { 整理(draft) != 整理(originalDraft) || !特别篇草稿.isEmpty }

    private func 整理(_ value: 作品编辑草稿) -> 作品编辑草稿 {
        var value = value
        value.持有 = value.持有.整理后 ?? 资源持有记录()
        return value
    }
    private var 是动画: Bool { entry.类型 == .anime }

    var body: some View {
        NavigationStack {
            Form {
                statusSection
                progressSection
                ratingSection
                datesSection
            }
            .disabled(isSaving)
            .scrollDisabled(格子拖动中)
            .environment(\.进度格子拖动中, $格子拖动中)
            .onChange(of: draft.状态) { _, status in
                applyAutomaticDates(for: status)
            }
            .navigationTitle("")
            .平台柔和滚动边缘(for: .top)
            .平台内联导航标题()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(editorNavigationTitle)
                        .lineLimit(1)
                }

                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        requestDismiss()
                    } label: {
                        Label("关闭", systemImage: "xmark")
                    }
                    .disabled(isSaving)
                    .放弃更改确认(
                        isPresented: $showDiscardAlert,
                        message: "尚未保存的状态、进度、评分或日期将会丢失。",
                        保存: { Task { await save() } },
                        放弃: { dismiss() }
                    )
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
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
                    .disabled(isSaving)
                }
            }
        }
        .interactiveDismissDisabled(hasChanges || isSaving)
        .弹窗尝试关闭时 {
            guard hasChanges, !isSaving, !格子拖动中 else { return }
            showDiscardAlert = true
        }
        .alert(
            "无法保存",
            isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )
        ) {
            Button("好") { saveError = nil }
        } message: {
            Text(verbatim: saveError ?? "")
        }
        .alert(
            正在输入 == .卷数 ? 卷数标题 : 进度标题,
            isPresented: Binding(get: { 正在输入 != nil }, set: { if !$0 { 正在输入 = nil } }),
            presenting: 正在输入
        ) { item in
            TextField(item == .卷数 ? 卷数标题 : 进度标题, text: $progressInput)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("好") {
                guard let value = Int(progressInput.trimmingCharacters(in: .whitespaces)) else { return }
                withAnimation(.snappy) {
                    switch item {
                    case .话数: draft.进度 = min(max(value, 0), entry.总数 ?? 99_999)
                    case .卷数: draft.卷数 = min(max(value, 0), entry.总卷数 ?? 9_999)
                    }
                }
            }
        } message: { item in
            if let total = item == .卷数 ? entry.总卷数 : entry.总数 {
                Text("输入0到\(total)之间的数字。")
            }
        }
        .alert("这是补标吗？", isPresented: $showDateCorrectionAlert) {
            Button("修改日期") {
                hasHandledDateCorrection = true
            }
            Button("留空日期") {
                hasHandledDateCorrection = true
                if automaticallyFilledStarted { draft.开始日期 = nil }
                if automaticallyFilledFinished { draft.完成日期 = nil }
                automaticallyFilledStarted = false
                automaticallyFilledFinished = false
                Task { await saveChanges() }
            }
            Button("无需操作", role: .cancel) {
                hasHandledDateCorrection = true
            }
        } message: {
            Text(verbatim: dateCorrectionAlertMessage)
        }
    }

    private var editorNavigationTitle: AttributedString {
        标题工具.生成格式化标题富文本(
            格式: String(localized: "编辑“%@”"),
            标题: title,
            基础大小: 17,
            是粗体: true
        )
    }

    private var dateCorrectionAlertMessage: String {
        String(
            format: 是动画
                ? String(localized: "你似乎已经看过“%@”。自动填充的观看日期可能不准确。")
                : String(localized: "你似乎已经读过“%@”。自动填充的阅读日期可能不准确。"),
            title.text
        )
    }

    // MARK: 分组

    private var statusSection: some View {
        Section {
            Picker("状态", selection: $draft.状态) {
                ForEach(资料库状态.allCases) { status in
                    Label(status.localizedTitle(for: entry.类型), systemImage: status.用户列表筛选.symbolName)
                        .tag(status)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("状态")
        }
    }

    private var 进度标题: LocalizedStringKey { 是动画 ? "已观看话数" : "已阅读话数" }
    private var 卷数标题: LocalizedStringKey { "已阅读卷数" }

    private var progressSection: some View {
        Section {
            // 赛博仓鼠模式下格子能在行里展开时，进度直接在格子上设置，不再显示加减号的步进器；
            // 没打开此模式，或数量太多、格子要进下一页时，仍用步进器
            if !(是动画 && 仓鼠模式.已启用 && 进度与收集行.在行里展开(进度: draft.进度, 收集: 已有话.wrappedValue, 总数: entry.总数)) {
                进度步进器(
                    标题: 进度标题,
                    systemImage: 是动画 ? "play.rectangle" : "book",
                    值: $draft.进度,
                    总数: entry.总数,
                    上限: 99_999,
                    项: .话数
                )
            }
            if 是动画 {
                进度与收集行(进度: $draft.进度, 收集: 已有话, 总数: entry.总数, 模式: $格子模式)
                特别篇进度行(
                    正篇ID: entry.id, 草稿: $特别篇草稿, 模式: $格子模式,
                    正篇已有选择器: 进度与收集行.在行里展开(进度: draft.进度, 收集: 已有话.wrappedValue, 总数: entry.总数)
                )
            } else {
                // 漫画与轻小说另外记已读卷数
                进度步进器(
                    标题: 卷数标题,
                    systemImage: "books.vertical",
                    值: $draft.卷数,
                    总数: entry.总卷数,
                    上限: 9_999,
                    项: .卷数
                )
            }
        } header: {
            Text("进度")
        }
    }

    private var 已有话: Binding<编号集合> {
        Binding(get: { draft.持有.话 ?? 编号集合() }, set: { draft.持有.话 = $0.isEmpty ? nil : $0 })
    }

    private func 进度步进器(
        标题: LocalizedStringKey,
        systemImage: String,
        值: Binding<Int>,
        总数: Int?,
        上限: Int,
        项: 进度项
    ) -> some View {
        // 图标和标题放在 Stepper 外面（LabeledContent 的标签），才会像其他行一样把图标排成一列、套用强调色，各行文字对齐；
        // Stepper 只显示加减按钮。绑定带动画，加减时数字使用系统的数字滚动效果
        LabeledContent {
            HStack {
                // 点按数字可以直接输入
                Button {
                    progressInput = String(值.wrappedValue)
                    正在输入 = 项
                } label: {
                    Text(verbatim: 总数.map { "\(值.wrappedValue)/\($0)" } ?? "\(值.wrappedValue)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(值.wrappedValue == 0 ? Color.secondary : Color.blue)
                        .contentTransition(.numericText(value: Double(值.wrappedValue)))
                }
                .buttonStyle(.borderless)
                .accessibilityHint(Text("输入数字"))
                Stepper(标题, value: 值.animation(.snappy), in: 0...(总数 ?? 上限))
                    .labelsHidden()
                    .fixedSize()
            }
        } label: {
            Label(标题, systemImage: systemImage)
        }
        .sensoryFeedback(.selection, trigger: 值.wrappedValue)
    }

    private var ratingSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("评分", systemImage: "star")
                    Spacer()
                    Text(verbatim: draft.评分 == 0 ? String(localized: "无") : "\(draft.评分)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(draft.评分 == 0 ? Color.secondary : Color.blue)
                        .contentTransition(.numericText(value: Double(draft.评分)))
                }

                HStack(spacing: 4) {
                    ForEach(0...10, id: \.self) { value in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(value == draft.评分 ? Color.blue : Color.secondary.opacity(0.12))
                            .overlay {
                                Text(verbatim: value == 0 ? "–" : "\(value)")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(value == draft.评分 ? Color.white : Color.secondary)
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
                                        updateRating(at: value.location.x, width: proxy.size.width)
                                    }
                            )
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("我的评分")
                .accessibilityValue(draft.评分 == 0 ? String(localized: "无") : "\(draft.评分)")
                .sensoryFeedback(.selection, trigger: draft.评分)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: withAnimation(.snappy) { draft.评分 = min(draft.评分 + 1, 10) }
                    case .decrement: withAnimation(.snappy) { draft.评分 = max(draft.评分 - 1, 0) }
                    @unknown default: break
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("评分")
        }
    }

    private var datesSection: some View {
        Section {
            optionalDateRow(
                title: "开始日期",
                systemImage: "calendar.badge.clock",
                date: Binding(
                    get: { draft.开始日期 },
                    set: {
                        draft.开始日期 = $0
                        automaticallyFilledStarted = false
                        hasManuallyModifiedDate = true
                    }
                )
            )
            optionalDateRow(
                title: "结束日期",
                systemImage: "calendar.badge.checkmark",
                date: Binding(
                    get: { draft.完成日期 },
                    set: {
                        draft.完成日期 = $0
                        automaticallyFilledFinished = false
                        hasManuallyModifiedDate = true
                    }
                )
            )
        } header: {
            Text(是动画 ? "观看日期" : "阅读日期")
        }
    }

    private func optionalDateRow(title: LocalizedStringKey, systemImage: String, date: Binding<Date?>) -> some View {
        HStack(spacing: 12) {
            Label(title, systemImage: systemImage)
            Spacer(minLength: 8)

            if let currentDate = date.wrappedValue {
                DatePicker(
                    title,
                    selection: Binding(get: { currentDate }, set: { date.wrappedValue = $0 }),
                    displayedComponents: .date
                )
                .datePickerStyle(.compact)
                .labelsHidden()

                Button {
                    date.wrappedValue = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("清除日期")
            } else {
                Button("操作.添加日期") {
                    date.wrappedValue = Calendar.current.startOfDay(for: Date())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.blue)
            }
        }
        .frame(height: 34)
    }

    // MARK: 行为

    private func updateRating(at location: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        let normalized = min(max(location / width, 0), 0.999_999)
        let value = min(Int(normalized * 11), 10)
        guard value != draft.评分 else { return }
        withAnimation(.snappy) { draft.评分 = value }
    }

    private func applyAutomaticDates(for status: 资料库状态) {
        let today = Calendar.current.startOfDay(for: Date())
        if autoFillStartDate, status == .inProgress || status == .completed, draft.开始日期 == nil {
            draft.开始日期 = today
            automaticallyFilledStarted = true
        }
        if autoFillFinishDate, status == .completed, draft.完成日期 == nil {
            draft.完成日期 = today
            automaticallyFilledFinished = true
        }
        // 看完时进度补满
        if status == .completed, let total = entry.总数, draft.进度 < total {
            draft.进度 = total
        }
        if status == .completed, !是动画, let total = entry.总卷数, draft.卷数 < total {
            draft.卷数 = total
        }
    }

    /// 刚加入资料库不久就从计划改成已看完或抛弃，多半是补标，自动填的日期可能不对。
    private var shouldAskDateCorrection: Bool {
        guard !hasHandledDateCorrection,
              !hasManuallyModifiedDate,
              automaticallyFilledStarted || automaticallyFilledFinished,
              originalDraft.状态 == .planning,
              draft.状态 == .completed || draft.状态 == .dropped else {
            return false
        }
        guard let added = entry.加入时间 else { return true }
        return Date().timeIntervalSince(added) <= 60 * 60
    }

    private func requestDismiss() {
        if hasChanges {
            showDiscardAlert = true
        } else {
            dismiss()
        }
    }

    @MainActor
    private func save() async {
        guard !isSaving else { return }
        guard hasChanges else {
            dismiss()
            return
        }
        if shouldAskDateCorrection {
            showDateCorrectionAlert = true
            return
        }
        await saveChanges()
    }

    @MainActor
    private func saveChanges() async {
        guard !isSaving else { return }
        isSaving = true
        saveError = nil
        do {
            try await 特别篇草稿.保存()
            特别篇草稿 = 特别篇进度草稿()
        } catch {
            isSaving = false
            saveError = error.localizedDescription
            return
        }
        guard 整理(draft) != 整理(originalDraft) else {
            isSaving = false
            dismiss()
            return
        }
        var updated = 本地资料库.shared.条目(id: entry.id) ?? entry
        updated.状态 = draft.状态
        updated.评分 = draft.评分 == 0 ? nil : draft.评分 * 10
        updated.进度 = draft.进度
        if !是动画 { updated.卷数 = draft.卷数 }
        updated.开始日期 = Self.string(from: draft.开始日期)
        updated.完成日期 = Self.string(from: draft.完成日期)
        updated.持有 = draft.持有.整理后
        // 只改了已有资源：这项记录只在资料库里，不需要推送到平台
        var listDraft = draft
        listDraft.持有 = originalDraft.持有
        guard listDraft != originalDraft else {
            本地资料库.shared.更新(updated, 记为更改: false)
            originalDraft = draft
            isSaving = false
            dismiss()
            return
        }
        let datesChanged = draft.开始日期 != originalDraft.开始日期 || draft.完成日期 != originalDraft.完成日期
        do {
            try await PaperVNSync中心.shared.存储(updated, 推送日期: datesChanged)
            originalDraft = draft
            isSaving = false
            dismiss()
        } catch {
            isSaving = false
            // 本地已经存储，推送失败的平台会在下次同步时重试
            saveError = error.localizedDescription
            originalDraft = draft
        }
    }

    private static func date(from value: String?) -> Date? {
        guard let value else { return nil }
        return dateFormatter.date(from: String(value.prefix(10)))
    }

    static func string(from date: Date?) -> String? {
        guard let date else { return nil }
        return dateFormatter.string(from: date)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}


#if DEBUG
// MARK: - 预览

#Preview("编辑资料库") {
    预览状态切换([
        .init("动画", 准备: { 本地资料库.shared.预览载入(预览数据.资料库条目) }) {
            作品资料库编辑页面(entry: 预览数据.我推的孩子.条目(.inProgress, 评分: 80, 进度: 7, 开始日期: "2023-04-12"), title: 预览数据.我推的孩子.标题结果)
        },
        .init("漫画", 准备: { 本地资料库.shared.预览载入(预览数据.资料库条目) }) {
            作品资料库编辑页面(entry: 预览数据.芙莉莲漫画.条目(.inProgress, 评分: 90, 进度: 128), title: 预览数据.芙莉莲漫画.标题结果)
        },
        .init("轻小说", 准备: { 本地资料库.shared.预览载入(预览数据.资料库条目) }) {
            作品资料库编辑页面(
                entry: 预览数据.狼与香辛料.条目(.completed, 评分: 90, 进度: 24, 开始日期: "2024-01-03", 完成日期: "2024-05-20"),
                title: 预览数据.狼与香辛料.标题结果
            )
        },
        // 一小时内加入的“计划观看”：改为“已观看”后存储会询问是否为补标
        .init("刚加入（试试补标提示）", 准备: { 本地资料库.shared.预览载入(预览数据.资料库条目) }) {
            作品资料库编辑页面(entry: 预览数据.刚加入的条目, title: 预览数据.芙莉莲第二季.标题结果)
        },
    ])
}

/// 打开时就显示“无法编辑资料库”提示；关闭后可以轻点按钮再显示。
private struct 无法编辑资料库提示预览: View {
    let 限制: PaperVNSync中心.资料库编辑限制
    @State private var 当前: PaperVNSync中心.资料库编辑限制?

    init(_ 限制: PaperVNSync中心.资料库编辑限制) {
        self.限制 = 限制
        _当前 = State(initialValue: 限制)
    }

    var body: some View {
        Button("显示提示") { 当前 = 限制 }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .无法编辑资料库提示($当前)
    }
}

#Preview("无法编辑资料库提示") {
    预览状态切换([
        .init("只登录了VNDB") {
            无法编辑资料库提示预览(.init(无法同步: [.vndb], 可登录: [.myAnimeList, .aniList]))
        },
        .init("只登录了Bangumi") {
            无法编辑资料库提示预览(.init(无法同步: [.bangumi], 可登录: [.myAnimeList, .aniList, .annict, .tmdb]))
        },
        .init("编辑漫画时只登录了Bangumi与Annict") {
            无法编辑资料库提示预览(.init(无法同步: [.bangumi, .annict], 可登录: [.myAnimeList, .aniList]))
        },
    ])
}
#endif
