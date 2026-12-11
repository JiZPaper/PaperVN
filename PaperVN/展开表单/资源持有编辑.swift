import SwiftUI

/// 动画资料库编辑页“进度”分组里的一行（赛博仓鼠模式）：同一组格子既设置看到第几话，也设置收集了哪些。
/// 数量不多时格子直接显示在这一行里；数量很多时写出收集了的区间，轻点进入 `进度与收集页面`。
/// 格子在行里展开时，编辑页不再显示加减号的步进器（见 `在行里展开`）；没有打开赛博仓鼠模式时不显示，进度仍用步进器。
struct 进度与收集行: View {
    @Binding var 进度: Int
    @Binding var 收集: 编号集合
    let 总数: Int?

    private var 仓鼠模式 = 赛博仓鼠模式状态(.anime)
    @Binding var 模式: 进度格子模式
    /// 不知道总数时，用“+”多显示出来的格子。
    @State private var 额外数量 = 0

    /// 超过这个数量就不在行里展开。
    private static let 内联上限 = 60

    /// 格子会不会直接展开在行里。展开时进度在格子上设置，编辑页不用再显示步进器。
    static func 在行里展开(进度: Int, 收集: 编号集合, 总数: Int?) -> Bool {
        max(总数 ?? 12, 收集.最大 ?? 0, 进度, 1) <= 内联上限
    }

    init(进度: Binding<Int>, 收集: Binding<编号集合>, 总数: Int?, 模式: Binding<进度格子模式>) {
        _进度 = 进度
        _收集 = 收集
        self.总数 = 总数
        _模式 = 模式
    }

    /// 不知道总数时先显示一季的长度，已经记录或看到更后面时显示到那里。
    private var 显示数量: Int {
        max(总数 ?? (12 + 额外数量), 收集.最大 ?? 0, 进度, 1)
    }

    var body: some View {
        if 仓鼠模式.已启用 {
            if 显示数量 <= Self.内联上限 {
                进度与收集格子(
                    进度: $进度, 收集: $收集, 总数: 总数, 显示数量: 显示数量, 模式: $模式,
                    添加: 总数 == nil && 显示数量 < Self.内联上限 ? { 额外数量 = 显示数量 + 1 - 12 } : nil
                ) {
                    进度格子模式选择器(模式: $模式)
                }
                .padding(.vertical, 4)
            } else {
                NavigationLink {
                    进度与收集页面(进度: $进度, 收集: $收集, 总数: 总数)
                } label: {
                    LabeledContent {
                        // 写出收集了的区间，不用点进去也能看出有哪些
                        Text(verbatim: 收集.isEmpty ? String(localized: "无") : 收集.显示文本)
                            .lineLimit(2)
                            .monospacedDigit()
                    } label: {
                        Label("动画已下载话数", systemImage: "internaldrive")
                    }
                }
            }
        }
    }
}

/// 数量很多时单独一页的格子。不知道总数（连载中）时可以自己设置显示到第几话。
struct 进度与收集页面: View {
    @Binding var 进度: Int
    @Binding var 收集: 编号集合
    let 总数: Int?

    @State private var 模式 = 进度格子模式.收集
    @State private var 显示数量: Int
    @State private var 拖动中 = false

    init(进度: Binding<Int>, 收集: Binding<编号集合>, 总数: Int?) {
        _进度 = 进度
        _收集 = 收集
        self.总数 = 总数
        _显示数量 = State(initialValue: max(总数 ?? 12, 收集.wrappedValue.最大 ?? 0, 进度.wrappedValue, 1))
    }

    private var 最少显示: Int { max(总数 ?? 1, 收集.最大 ?? 1, 进度) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if 总数 == nil {
                    Stepper(value: $显示数量, in: 最少显示...编号集合.上限) {
                        HStack {
                            Text("数量")
                            Spacer()
                            TextField(
                                "数量",
                                value: Binding(
                                    get: { 显示数量 },
                                    set: { 显示数量 = min(max($0, 最少显示), 编号集合.上限) }
                                ),
                                format: .number.grouping(.never)
                            )
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(Color.blue)
                            .frame(maxWidth: 90)
                        }
                    }
                }

                进度与收集格子(
                    进度: $进度, 收集: $收集, 总数: 总数,
                    显示数量: max(显示数量, 最少显示), 模式: $模式, 大格子: true
                ) {
                    进度格子模式选择器(模式: $模式)
                }
            }
            .padding()
        }
        .scrollDisabled(拖动中)
        .environment(\.进度格子拖动中, $拖动中)
        .navigationTitle("动画已下载话数")
        .平台柔和滚动边缘(for: .top)
        .平台内联导航标题()
    }
}

#Preview("进度与收集") {
    @Previewable @State var progress = 7
    @Previewable @State var owned = 编号集合(1...9)
    @Previewable @State var mode = 进度格子模式.进度
    Form {
        进度与收集格子(进度: $progress, 收集: $owned, 总数: 24, 显示数量: 24, 模式: $mode) {
            进度格子模式选择器(模式: $mode)
        }
    }
}
