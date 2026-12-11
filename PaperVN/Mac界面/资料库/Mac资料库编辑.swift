import SwiftUI

/// 日期字段：可以清除的日期选择器。
private struct Mac可选日期: View {
    let 标题: LocalizedStringKey
    @Binding var 日期: Date?

    var body: some View {
        LabeledContent(标题) {
            HStack {
                if let 日期 {
                    DatePicker("", selection: Binding(get: { 日期 }, set: { self.日期 = $0 }), displayedComponents: .date)
                        .labelsHidden()
                    Button {
                        self.日期 = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除")
                } else {
                    Button("设置日期") { 日期 = .now }
                }
            }
        }
    }
}

private enum Mac日期格式 {
    static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func date(_ value: String?) -> Date? { value.flatMap { formatter.date(from: String($0.prefix(10))) } }
    static func string(_ date: Date?) -> String? { date.map(formatter.string(from:)) }
}

/// 编辑资料库里的视觉小说：状态、评分、开始与结束日期。保存走 VNDB服务（没登录 VNDB 时写进本地资料库）。
struct Mac视觉小说资料库编辑: View {
    let vnID: String
    let 标题: String

    @EnvironmentObject private var auth: 用户登录
    @Environment(\.dismiss) private var dismiss
    @AppStorage(App设置键.autoFillStartDate) private var autoFillStartDate = true
    @AppStorage(App设置键.autoFillFinishDate) private var autoFillFinishDate = true
    @State private var 状态: 用户列表筛选 = .planning
    @State private var 评分 = 0
    @State private var 开始: Date?
    @State private var 结束: Date?
    @State private var 原始: (用户列表筛选, Int, Date?, Date?)?
    @State private var 正在保存 = false
    @State private var 错误: String?

    private var item: 用户列表项目? {
        本地资料库.shared.视觉小说条目(vnID: vnID)?.vndb
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("状态", selection: $状态) {
                        ForEach(用户列表筛选.allCases.filter { $0 != .all }) { Text(verbatim: $0.localizedTitle).tag($0) }
                    }
                    Picker("评分", selection: $评分) {
                        Text("无").tag(0)
                        ForEach((1...10).reversed(), id: \.self) { Text(verbatim: String($0)).tag($0) }
                    }
                    Mac可选日期(标题: "开始日期", 日期: $开始)
                    Mac可选日期(标题: "结束日期", 日期: $结束)
                } header: {
                    Text(verbatim: 标题)
                } footer: {
                    if let 错误 { Text(verbatim: 错误).foregroundStyle(.red) }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") { Task { await 保存() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(正在保存)
            }
            .padding()
        }
        .frame(width: 440)
        .onAppear(perform: 读取)
        .onChange(of: 状态) { _, status in
            let today = Date.now
            if autoFillStartDate, status == .playing || status == .finished, 开始 == nil { 开始 = today }
            if autoFillFinishDate, status == .finished, 结束 == nil { 结束 = today }
        }
    }

    private func 读取() {
        guard 原始 == nil else { return }
        状态 = item?.primaryStatus ?? .planning
        评分 = (item?.vote ?? 0) / 10
        开始 = Mac日期格式.date(item?.started)
        结束 = Mac日期格式.date(item?.finished)
        原始 = (状态, 评分, 开始, 结束)
    }

    private func 保存() async {
        guard let 原始 else { return }
        guard !auth.token.isEmpty || 本地资料库.shared.所有者 != nil else {
            错误 = String(localized: "请先在“账户”中登录Paper账户或任意平台账户。")
            return
        }
        正在保存 = true
        defer { 正在保存 = false }
        do {
            try await VNDB服务.shared.updateUserListEntry(
                token: auth.token,
                vnID: vnID,
                status: item != nil && 状态 == 原始.0 ? nil : 状态,
                vote: 评分 == 0 ? nil : 评分 * 10,
                updateVote: 评分 != 原始.1,
                started: Mac日期格式.string(开始),
                updateStarted: 开始 != 原始.2,
                finished: Mac日期格式.string(结束),
                updateFinished: 结束 != 原始.3,
                existingLabels: item?.labels ?? []
            )
            NotificationCenter.default.post(name: .paperVNLibraryDidChange, object: vnID)
            dismiss()
        } catch {
            错误 = error.localizedDescription
        }
    }
}

/// 编辑资料库里的动画、漫画与轻小说：状态、评分、进度、卷数、日期。保存走 PaperVN Sync（和 iOS 的作品资料库编辑相同）。
struct Mac作品资料库编辑: View {
    let entry: 本地资料库条目
    let 标题: String

    @Environment(\.dismiss) private var dismiss
    @AppStorage(App设置键.autoFillStartDate) private var autoFillStartDate = true
    @AppStorage(App设置键.autoFillFinishDate) private var autoFillFinishDate = true
    @State private var 状态: 资料库状态 = .planning
    @State private var 评分 = 0
    @State private var 进度 = 0
    @State private var 卷数 = 0
    @State private var 开始: Date?
    @State private var 结束: Date?
    @State private var 特别篇草稿 = 特别篇进度草稿()
    @State private var 格子模式 = 进度格子模式.进度
    @State private var 已读取 = false
    @State private var 正在保存 = false
    @State private var 错误: String?

    private var 是动画: Bool { entry.类型 == .anime }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("状态", selection: $状态) {
                        ForEach(资料库状态.allCases) { Text(verbatim: $0.localizedTitle(for: entry.类型)).tag($0) }
                    }
                    Picker("评分", selection: $评分) {
                        Text("无").tag(0)
                        ForEach((1...10).reversed(), id: \.self) { Text(verbatim: String($0)).tag($0) }
                    }
                    LabeledContent(是动画 ? "已观看" : "已阅读") {
                        HStack {
                            TextField("", value: $进度, format: .number)
                                .labelsHidden()
                                .frame(width: 60)
                                .multilineTextAlignment(.trailing)
                            Stepper("", value: $进度, in: 0...(entry.总数 ?? 100_000))
                                .labelsHidden()
                            if let total = entry.总数 { Text(verbatim: "/ \(total)").foregroundStyle(.secondary) }
                        }
                    }
                    if 是动画 {
                        特别篇进度行(正篇ID: entry.id, 草稿: $特别篇草稿, 模式: $格子模式)
                    } else {
                        LabeledContent("卷") {
                            HStack {
                                TextField("", value: $卷数, format: .number)
                                    .labelsHidden()
                                    .frame(width: 60)
                                    .multilineTextAlignment(.trailing)
                                Stepper("", value: $卷数, in: 0...(entry.总卷数 ?? 10_000))
                                    .labelsHidden()
                                if let total = entry.总卷数 { Text(verbatim: "/ \(total)").foregroundStyle(.secondary) }
                            }
                        }
                    }
                    Mac可选日期(标题: "开始日期", 日期: $开始)
                    Mac可选日期(标题: "结束日期", 日期: $结束)
                } header: {
                    Text(verbatim: 标题)
                } footer: {
                    if let 错误 { Text(verbatim: 错误).foregroundStyle(.red) }
                }
            }
            .formStyle(.grouped)
            .disabled(正在保存)
            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }
                    .disabled(正在保存)
                    .keyboardShortcut(.cancelAction)
                Button("保存") { Task { await 保存() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(正在保存)
            }
            .padding()
        }
        .frame(width: 440)
        .onAppear {
            guard !已读取 else { return }
            已读取 = true
            状态 = entry.状态 ?? .planning
            评分 = (entry.评分 ?? 0) / 10
            进度 = entry.进度 ?? 0
            卷数 = entry.卷数 ?? 0
            开始 = Mac日期格式.date(entry.开始日期)
            结束 = Mac日期格式.date(entry.完成日期)
        }
        .onChange(of: 状态) { _, status in
            if autoFillStartDate, status == .inProgress || status == .completed, 开始 == nil { 开始 = .now }
            if autoFillFinishDate, status == .completed, 结束 == nil { 结束 = .now }
            if status == .completed, let total = entry.总数 { 进度 = total }
        }
    }

    private func 保存() async {
        正在保存 = true
        defer { 正在保存 = false }
        do {
            try await 特别篇草稿.保存()
            特别篇草稿 = 特别篇进度草稿()
        } catch {
            错误 = error.localizedDescription
            return
        }
        guard 状态 != (entry.状态 ?? .planning) || 评分 != (entry.评分 ?? 0) / 10
                || 进度 != (entry.进度 ?? 0) || 卷数 != (entry.卷数 ?? 0)
                || 开始 != Mac日期格式.date(entry.开始日期) || 结束 != Mac日期格式.date(entry.完成日期) else {
            dismiss()
            return
        }
        var updated = 本地资料库.shared.条目(id: entry.id) ?? entry
        let datesChanged = Mac日期格式.string(开始) != updated.开始日期 || Mac日期格式.string(结束) != updated.完成日期
        updated.状态 = 状态
        updated.评分 = 评分 == 0 ? nil : 评分 * 10
        updated.进度 = 进度
        if !是动画 { updated.卷数 = 卷数 }
        updated.开始日期 = Mac日期格式.string(开始)
        updated.完成日期 = Mac日期格式.string(结束)
        do {
            try await PaperVNSync中心.shared.存储(updated, 推送日期: datesChanged)
            dismiss()
        } catch {
            // 本地已经存储，推送失败的平台会在下次同步时重试
            错误 = error.localizedDescription
        }
    }
}
