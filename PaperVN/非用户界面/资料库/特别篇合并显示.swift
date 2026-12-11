import SwiftUI

/// 资料库设置“特别篇与正篇合并显示”：像 Bangumi、TMDB 一样，把特别篇、OVA、总集篇放在所属的正篇里显示。
///
/// 只改显示：资料库里每部特别篇仍是单独的作品，有自己的状态、进度和评分，在各平台上分别同步。
/// 所属关系来自作品映射（`作品映射.正篇`，由几个来源一致确认后才写入，不确定的不合并，照常单独显示）。
/// 正篇不在资料库里时，特别篇也照常单独显示。
nonisolated enum 特别篇合并显示 {
    static let 启用键 = "libraryMergesSpecials"

    static var 已启用: Bool { UserDefaults.standard.bool(forKey: 启用键) }

    /// 正篇的编号 → 资料库里属于它的特别篇（按作品映射里的顺序）。只列出正篇也在资料库里的。
    static func 分组(_ entries: some Sequence<本地资料库条目>) -> [String: [本地资料库条目]] {
        let anime = entries.filter { $0.类型 == .anime }
        let keys = Set(anime.map(\.id))
        var byParent: [String: [本地资料库条目]] = [:]
        for entry in anime {
            guard let parent = 作品映射.正篇(entry.id, 类型: .anime), parent != entry.id, keys.contains(parent) else { continue }
            byParent[parent, default: []].append(entry)
        }
        for (parent, specials) in byParent {
            let order = 作品映射.特别篇(parent, 类型: .anime)
            byParent[parent] = specials.sorted { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
        }
        return byParent
    }

    /// 映射只记录所属正篇。标题明确标出总集篇时沿用该类别，其余合并条目使用通称。
    @MainActor static func 类别标题(_ entry: 本地资料库条目) -> LocalizedStringKey {
        let titles = entry.全部标题 + [entry.日文标题].compactMap { $0 }
        let recapMarkers = ["总集篇", "總集篇", "総集篇", "総集編", "总集编", "總集編", "총집편"]
        let isRecap = titles.contains { title in
            recapMarkers.contains(where: title.contains)
                || title.range(of: #"\brecaps?\b"#, options: [.caseInsensitive, .regularExpression]) != nil
        }
        return isRecap ? "总集篇" : "番外篇"
    }

    struct 进度: Equatable {
        let 已看完: Int
        let 总数: Int
        /// 赛博仓鼠模式：已下载完几部特别篇。未启用或整组没有任何下载记录时为 nil。
        var 已下载: Int? = nil
    }

    /// 单部特别篇是否已下载完：有总话数时看是否收齐全部话数，不知道总话数时有任意收集记录即算已下载。
    static func 已下载完(_ special: 本地资料库条目) -> Bool {
        guard let 话 = special.持有?.话, !话.isEmpty else { return false }
        if let total = special.总数, total > 0 {
            return 话.数量(不超过: total) >= total
        }
        return true
    }

    /// 列表行上的标记：看完了几部 / 资料库里一共几部；启用赛博仓鼠模式且有下载记录时同时统计已下载完几部。
    static func 标记进度(_ specials: [本地资料库条目], 包含下载: Bool = false) -> 进度? {
        guard !specials.isEmpty else { return nil }
        let completed = specials.count { $0.状态 == .completed }
        let owned = 包含下载 ? specials.count(where: 已下载完) : nil
        return 进度(已看完: completed, 总数: specials.count, 已下载: owned)
    }
}

/// 特别篇与正篇合并显示：资料库列表里收在正篇里的特别篇，一个图标加“已完成几部/一共几部”。
struct 特别篇标记: View {
    let 已完成: Int
    let 总数: Int
    var 是下载 = false

    init(进度: 特别篇合并显示.进度) {
        self.已完成 = 进度.已看完
        self.总数 = 进度.总数
        self.是下载 = false
    }

    init(已完成: Int, 总数: Int, 是下载: Bool = false) {
        self.已完成 = 已完成
        self.总数 = 总数
        self.是下载 = 是下载
    }

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "rectangle.stack.fill")
                .imageScale(.small)
            Text(verbatim: "\(已完成)/\(总数)")
                .monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            是下载
                ? Text("特别篇共\(总数)部，已下载\(已完成)部")
                : Text("特别篇共\(总数)部，已看完\(已完成)部")
        )
    }
}

/// 只暂存从正篇方格改过的字段，保存时合到特别篇的最新记录。
struct 特别篇进度草稿 {
    var 观看: [String: Int] = [:]
    var 下载: [String: 编号集合] = [:]
    var isEmpty: Bool { 观看.isEmpty && 下载.isEmpty }

    static func 已看(_ entry: 本地资料库条目) -> Int {
        entry.进度 ?? (entry.状态 == .completed ? entry.总数 : nil) ?? 0
    }

    @MainActor
    func 保存() async throws {
        for id in Set(观看.keys).union(下载.keys).sorted() {
            guard var entry = 本地资料库.shared.条目.first(where: { $0.id == id }) else { continue }
            let owned = 下载[id]
            let ownedChanged = owned != nil && owned != (entry.持有?.话 ?? 编号集合())
            if let owned, ownedChanged {
                entry.持有 = 资源持有记录(话: owned).整理后
            }
            if let watched = 观看[id], watched != Self.已看(entry) {
                try await PaperVNSync中心.shared.修改(entry, 进度: watched)
            } else if ownedChanged {
                本地资料库.shared.更新(entry, 记为更改: false)
            }
        }
    }
}

struct 特别篇进度行: View {
    let 正篇ID: String
    @Binding var 草稿: 特别篇进度草稿
    @Binding var 模式: 进度格子模式
    var 正篇已有选择器 = false

    @AppStorage(特别篇合并显示.启用键) private var 合并显示 = false
    @ObservedObject private var library = 本地资料库.shared
    @作品列表标题偏好读取 private var 标题偏好
    private var 仓鼠模式 = 赛博仓鼠模式状态(.anime)
    @State private var 正在编辑: 本地资料库条目?
    #if !os(macOS)
    @State private var 正在批量编辑 = false
    #endif

    init(正篇ID: String, 草稿: Binding<特别篇进度草稿>, 模式: Binding<进度格子模式>, 正篇已有选择器: Bool = false) {
        self.正篇ID = 正篇ID
        _草稿 = 草稿
        _模式 = 模式
        self.正篇已有选择器 = 正篇已有选择器
    }

    var body: some View {
        if 合并显示, let specials = 特别篇合并显示.分组(library.条目)[正篇ID] {
            VStack(alignment: .leading, spacing: 12) {
                if 仓鼠模式.已启用 && !正篇已有选择器 {
                    进度格子模式选择器(模式: $模式)
                }
                ForEach(specials) { special in
                    特别篇话数格子(
                        总数: special.总数,
                        进度: Binding(
                            get: { 草稿.观看[special.id] ?? 特别篇进度草稿.已看(special) },
                            set: { 草稿.观看[special.id] = $0 == 特别篇进度草稿.已看(special) ? nil : $0 }
                        ),
                        收集: Binding(
                            get: { 草稿.下载[special.id] ?? special.持有?.话 ?? 编号集合() },
                            set: { 草稿.下载[special.id] = $0 == (special.持有?.话 ?? 编号集合()) ? nil : $0 }
                        ),
                        模式: 仓鼠模式.已启用 ? $模式 : .constant(.进度), 显示收集: 仓鼠模式.已启用
                    ) {
                        VStack(alignment: .leading, spacing: 3) {
                            Menu {
                                Button("编辑") { 正在编辑 = special }
                                    .disabled(草稿.观看[special.id] != nil || 草稿.下载[special.id] != nil)
                                #if !os(macOS)
                                if specials.count > 1 {
                                    Button("编辑所有特别篇") { 正在批量编辑 = true }
                                        .disabled(!草稿.isEmpty)
                                }
                                #endif
                            } label: {
                                Text(特别篇合并显示.类别标题(special))
                                    .foregroundStyle(Color.primary)
                            }
                            .menuIndicator(.hidden)
                            .buttonStyle(.borderless)
                            .tint(.primary)

                            多语言列表文本(标题(special), 层级: .副标题)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
            #if os(iOS)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            #endif
            .sheet(item: $正在编辑) { special in
                #if os(macOS)
                Mac作品资料库编辑(entry: special, 标题: 标题(special).text)
                #else
                作品资料库编辑页面(entry: special, title: 标题(special))
                    .平台近全屏弹窗(dragIndicator: .visible)
                #endif
            }
            #if !os(macOS)
            .sheet(isPresented: $正在批量编辑) {
                资料库批量编辑页面(entries: specials, 类型: .anime, vndbToken: "") {}
                    .平台近全屏弹窗(dragIndicator: .visible)
            }
            #endif
        }
    }

    private func 标题(_ special: 本地资料库条目) -> 标题工具.标题结果 {
        作品列表行内容(special, 标题: 标题偏好).主标题
    }
}

private struct 特别篇话数格子<行标题: View>: View {
    let 总数: Int?
    @Binding var 进度: Int
    @Binding var 收集: 编号集合
    @Binding var 模式: 进度格子模式
    let 显示收集: Bool
    @ViewBuilder var 标题: () -> 行标题
    @State private var 页 = 0

    var body: some View {
        let 数量 = max(1, 总数 ?? min(编号集合.上限, max(进度, 收集.最大 ?? 0) + 1), 进度, 收集.最大 ?? 0)
        let 末页 = (数量 - 1) / 60
        let 当前页 = min(页, 末页)
        let 首话 = 当前页 * 60 + 1
        VStack(alignment: .leading, spacing: 6) {
            进度与收集格子(
                进度: $进度, 收集: $收集, 总数: 总数, 显示数量: min(60, 数量 - 首话 + 1),
                模式: $模式, 首话: 首话, 显示收集: 显示收集, 标题: 标题
            )
            if 末页 > 0 {
                Stepper(value: Binding(get: { 当前页 }, set: { 页 = $0 }), in: 0...末页) {
                    Text(verbatim: "\(首话)–\(min(数量, 首话 + 59))")
                        .monospacedDigit()
                }
            }
        }
    }
}
