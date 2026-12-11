import SwiftUI

/// 搜索结果、标签/制作人员/会社的作品一览在“列表”显示方式下用的原生表格（与资料库的表格同一种样式）。
/// 每行的内容来自与 iOS 相同的 作品列表行内容（作品列表场景.search：开发商、类型、发行日期、平均评分、篇幅）。
struct Mac作品表格行: Identifiable {
    let id: String
    let 内容: 作品列表行内容
    let 封面: String?
    var 色情: Double?
    var 暴力: Double?
    var 额外限制 = false
    let 路由: Mac路由?

    var 标题排序: String { 内容.主标题.text }
    var 开发商文本: String { 内容.开发商.map(\.name).joined(separator: "、") }
    var 类型文本: String { 内容.类型?.localizedTitle ?? "" }
    var 发行排序: String { 内容.发行日期 ?? "" }
    var 篇幅文本: String { 内容.篇幅 ?? "" }

    /// 10–100
    var 平均评分: Double {
        switch 内容.平均评分 {
        case let .视觉小说(_, rating, _)?: rating ?? 0
        case let .数值(value)?: value
        case nil: 0
        }
    }
}

struct Mac作品表格: View {
    let 行们: [Mac作品表格行]
    /// 滚动到最后一行时载入下一页
    var 载入更多: (() -> Void)?

    @State private var 选中: Set<String> = []
    @State private var 排序: [KeyPathComparator<Mac作品表格行>] = []
    @State private var 打开: Mac路由?
    @AppStorage(App设置键.staffNameLang) private var staffNameLang: 制作人员语言 = .romaji

    private var 有开发商: Bool { 行们.contains { !$0.内容.开发商.isEmpty } }
    private var 有类型: Bool { 行们.contains { $0.内容.类型 != nil } }
    private var 有篇幅: Bool { 行们.contains { $0.内容.篇幅 != nil } }

    var body: some View {
        let rows = 排序.isEmpty ? 行们 : 行们.sorted(using: 排序)
        let lastID = 行们.last?.id
        Table(rows, selection: $选中, sortOrder: $排序) {
            TableColumn("标题", value: \.标题排序) { row in
                HStack(spacing: 10) {
                    Mac封面(url: row.封面, sexual: row.色情, violence: row.暴力, 宽度: 30, 圆角: Mac圆角.小封面, 额外限制: row.额外限制)
                    VStack(alignment: .leading, spacing: 1) {
                        Mac标题文本(row.内容.主标题, 基础大小: 13, 粗体: true)
                            .lineLimit(1)
                        if let subtitle = row.内容.副标题 {
                            Mac标题文本(subtitle, 基础大小: 11)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 2)
                .onAppear { if row.id == lastID { 载入更多?() } }
            }
            .width(min: 220, ideal: 380)
            TableColumn("开发商", value: \.开发商文本) { row in
                Text(标题工具.生成富文本(
                    文本: row.内容.开发商.map { 人物名称工具.显示名称(name: $0.name, original: $0.original, 偏好: staffNameLang) }.joined(separator: "、"),
                    isJapanese: staffNameLang == .original, 基础大小: 13, 日文字体名称: "HiraginoSans-W4",
                    语言来源已知: false, 空格视为日语: true, 精确字号: true
                ))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .width(min: 90, ideal: 150)
            .customizationID("developers")
            .defaultVisibility(有开发商 ? .visible : .hidden)
            TableColumn("类型", value: \.类型文本) { row in
                Text(verbatim: row.类型文本).foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 80)
            .customizationID("type")
            .defaultVisibility(有类型 ? .visible : .hidden)
            TableColumn("发行日期", value: \.发行排序) { row in
                Text(verbatim: row.内容.发行日期 ?? "").monospacedDigit().foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 96)
            TableColumn("平均评分", value: \.平均评分) { row in
                Text(verbatim: row.平均评分 > 0 ? String(format: "%.1f", row.平均评分 / 10) : "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 76)
            TableColumn("篇幅", value: \.篇幅文本) { row in
                Text(verbatim: row.篇幅文本).foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 80)
            .customizationID("length")
            .defaultVisibility(有篇幅 ? .visible : .hidden)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds()
        // 列表（表格）的顶部边缘用硬边缘，和“访达”“音乐”的列表相同
        .scrollEdgeEffectStyle(.hard, for: .top)
        .contextMenu(forSelectionType: String.self) { _ in
        } primaryAction: { ids in
            guard let id = ids.first else { return }
            打开 = 行们.first { $0.id == id }?.路由
        }
        .navigationDestination(item: $打开) { $0.目标页面 }
    }
}

/// 网格与列表两种显示方式（资料库、搜索结果、作品一览共用）
enum Mac显示方式: String {
    case grid, list
}

/// 工具栏里切换网格、列表的分段控件
struct Mac显示方式选择: View {
    @Binding var 方式: Mac显示方式

    var body: some View {
        Picker("显示方式", selection: $方式) {
            Label("以图标显示", systemImage: "square.grid.2x2").tag(Mac显示方式.grid)
            Label("以列表显示", systemImage: "list.bullet").tag(Mac显示方式.list)
        }
        .pickerStyle(.segmented)
    }
}
