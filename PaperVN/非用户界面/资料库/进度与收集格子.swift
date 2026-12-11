import Combine
import SwiftUI

/// 赛博仓鼠模式对某个类型是否生效：打开了此模式并且登录了 Paper账户。收集进度只记录动画。
struct 赛博仓鼠模式状态: DynamicProperty {
    @AppStorage(赛博仓鼠模式.启用键) private var enabled = false
    // 只关心是否已登录：直接观察 PaperAccount账户 时，备份进度等任何变化都会让资料库每一行重新计算，滚动会卡
    @ObservedObject private var login = 赛博仓鼠模式登录状态.shared
    private let type: 作品类型

    init(_ type: 作品类型) {
        self.type = type
    }

    var 已启用: Bool { type == .anime && enabled && login.已登录 }
}

/// 只在 Paper账户登录状态改变时通知。
@MainActor
final class 赛博仓鼠模式登录状态: ObservableObject {
    static let shared = 赛博仓鼠模式登录状态()

    @Published private(set) var 已登录: Bool
    private var cancellable: AnyCancellable?

    private init() {
        let account = PaperAccount账户.shared
        已登录 = account.isLoggedIn
        cancellable = account.objectWillChange
            // objectWillChange 在值改变之前发出，下一轮再读
            .receive(on: DispatchQueue.main)
            .map { _ in account.isLoggedIn }
            .removeDuplicates()
            .sink { [weak self] value in
                guard let self, self.已登录 != value else { return }
                self.已登录 = value
            }
    }
}

extension EnvironmentValues {
    /// 手指正在格子上连续滑动选择。所在的列表要停止滚动，下拉关闭的手势也不要响应。
    @Entry var 进度格子拖动中: Binding<Bool> = .constant(false)
}

/// 格子上轻点、滑动改的是哪一项。
enum 进度格子模式: Hashable {
    /// 看到第几话。
    case 进度
    /// 收集了哪些。
    case 收集
}

/// 一行一行排列的格子，每格一样宽。和 `LazyVGrid(.adaptive)` 排法相同，但一次排完，
/// 并且由 `位置` 算出手指下面是第几格，用来连续滑动选择。
private struct 格子排列: Layout {
    let 最小宽度: CGFloat
    let 间距: CGFloat
    let 高度: CGFloat

    func 列数(宽度: CGFloat) -> Int {
        max(1, Int((宽度 + 间距) / (最小宽度 + 间距)))
    }

    /// 手指在 `point` 时下面的格子（从 0 开始）。超出范围时取最近的一格。
    func 位置(_ point: CGPoint, 宽度: CGFloat, 数量: Int) -> Int? {
        guard 数量 > 0, 宽度 > 0 else { return nil }
        let columns = 列数(宽度: 宽度)
        let cellWidth = (宽度 - 间距 * CGFloat(columns - 1)) / CGFloat(columns)
        let rows = (数量 + columns - 1) / columns
        let column = min(max(Int(point.x / (cellWidth + 间距)), 0), columns - 1)
        let row = min(max(Int(point.y / (高度 + 间距)), 0), rows - 1)
        return min(row * columns + column, 数量 - 1)
    }

    /// 轻点的位置正好在某一格上（不算格子之间的空隙和外面）。
    func 轻点位置(_ point: CGPoint, 宽度: CGFloat, 数量: Int) -> Int? {
        guard 数量 > 0, 宽度 > 0, point.x >= 0, point.y >= 0, point.x <= 宽度 else { return nil }
        let columns = 列数(宽度: 宽度)
        let cellWidth = (宽度 - 间距 * CGFloat(columns - 1)) / CGFloat(columns)
        let column = Int(point.x / (cellWidth + 间距))
        let row = Int(point.y / (高度 + 间距))
        guard column < columns else { return nil }
        let index = row * columns + column
        return index < 数量 ? index : nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? (最小宽度 * 8 + 间距 * 7)
        let columns = 列数(宽度: width)
        let rows = (subviews.count + columns - 1) / columns
        return CGSize(width: width, height: rows == 0 ? 0 : CGFloat(rows) * 高度 + CGFloat(rows - 1) * 间距)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = 列数(宽度: bounds.width)
        let cellWidth = (bounds.width - 间距 * CGFloat(columns - 1)) / CGFloat(columns)
        for (index, subview) in subviews.enumerated() {
            let x = bounds.minX + CGFloat(index % columns) * (cellWidth + 间距)
            let y = bounds.minY + CGFloat(index / columns) * (高度 + 间距)
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: cellWidth, height: 高度))
        }
    }
}

/// 动画的话数格子：一格一话，同时显示看到哪里和收集了哪些。
/// 看过的填蓝色，收集了的下面有一个圆点。上面的选择器决定改哪一项：
/// “观看”时轻点设为看到这里（再点一次退回上一话），“收集”时轻点切换有没有。手指横向滑动可以连续选择。
/// 轻点右边的数字可以直接输入。
struct 进度与收集格子<行标题: View>: View {
    @Binding var 进度: Int
    @Binding var 收集: 编号集合
    let 总数: Int?
    let 显示数量: Int
    @Binding var 模式: 进度格子模式
    var 大格子 = false
    var 首话 = 1
    var 显示收集 = true
    /// 不知道总数时多显示一格；为 nil 时不显示“+”。
    var 添加: (() -> Void)?
    @ViewBuilder var 标题: () -> 行标题

    @Environment(\.进度格子拖动中) private var 拖动中
    @State private var 宽度: CGFloat = 0
    @State private var 拖动阶段 = 拖动阶段值.未定
    /// 手势被系统取消（例如开始滚动）时也能复原。
    @GestureState private var 手指按下 = false
    @State private var 正在输入 = false
    @State private var 输入文本 = ""

    private enum 拖动阶段值: Equatable {
        case 未定
        /// 竖着滑动：交给列表滚动。
        case 忽略
        /// 横着滑动：连续选择。`收集` 为这次是记为已收集还是取消；`上一格` 为上一次经过的格子。
        case 选择(收集: Bool, 上一格: Int)
    }

    private var 排列: 格子排列 {
        格子排列(最小宽度: 大格子 ? 46 : 34, 间距: 大格子 ? 6 : 4, 高度: 大格子 ? 44 : 34)
    }

    private var 上限: Int { 总数 ?? 编号集合.上限 }

    private var 数量文本: String {
        switch 模式 {
        case .进度: 总数.map { "\(进度)/\($0)" } ?? "\(进度)"
        case .收集: 总数.map { "\(收集.数量(不超过: $0))/\($0)" } ?? "\(收集.数量)"
        }
    }

    private var 输入标题: LocalizedStringKey {
        模式 == .进度 ? "已观看话数" : "动画已下载话数"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                标题()

                Spacer(minLength: 4)

                Button {
                    输入文本 = String(模式 == .进度 ? 进度 : 收集.数量(不超过: 上限))
                    正在输入 = true
                } label: {
                    Text(verbatim: 数量文本)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(Color.blue)
                        .contentTransition(.numericText())
                }
                .buttonStyle(.borderless)
                .accessibilityHint(Text("输入数字"))
            }

            格子区域
        }
        #if os(iOS)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        #endif
        .sensoryFeedback(.selection, trigger: 进度)
        .sensoryFeedback(.selection, trigger: 收集)
        .alert(输入标题, isPresented: $正在输入) {
            TextField(输入标题, text: $输入文本)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            Button("取消", role: .cancel) {}
            Button("好") { 应用输入() }
        } message: {
            if let 总数 {
                Text("输入0到\(总数)之间的数字。")
            }
        }
    }

    private var 格子区域: some View {
        let layout = 排列
        return layout {
            ForEach(首话..<(首话 + 显示数量), id: \.self) { number in
                格子(number)
            }
            if let 添加 {
                Button(action: 添加) {
                    RoundedRectangle(cornerRadius: 大格子 ? 8 : 6, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3]))
                        .overlay {
                            Image(systemName: "plus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("操作.添加"))
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { 宽度 = $0 }
        .contentShape(Rectangle())
        // 和列表的滚动同时识别：竖着滑动照常滚动，横着滑动才开始连续选择，开始后列表停止滚动
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .updating($手指按下) { _, state, _ in state = true }
                .onChanged(拖动中变化)
                .onEnded(拖动结束)
        )
        .onChange(of: 手指按下) { _, pressed in
            if !pressed { 结束选择() }
        }
    }

    private func 格子(_ number: Int) -> some View {
        let 已看 = number <= 进度
        let 已收集 = 显示收集 && 收集.包含(number)
        return RoundedRectangle(cornerRadius: 大格子 ? 8 : 6, style: .continuous)
            .fill(已看 ? Color.blue : Color.secondary.opacity(0.12))
            .overlay {
                VStack(spacing: 2) {
                    Text(verbatim: "\(number)")
                        .font((大格子 ? Font.callout : Font.caption).monospacedDigit().weight(.semibold))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    // 收集了的有一个圆点；位置始终留着，数字不会上下跳
                    Circle()
                        .frame(width: 4, height: 4)
                        .opacity(已收集 ? 1 : 0)
                }
                .foregroundStyle(已看 ? Color.white : 已收集 ? Color.blue : Color.secondary)
                .padding(.horizontal, 2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text(verbatim: "\(number)"))
            .accessibilityValue(Text(verbatim: [
                已看 ? String(localized: "已观看") : nil,
                已收集 ? String(localized: "已下载") : nil,
            ].compactMap { $0 }.joined(separator: " ")))
            .accessibilityAction { 轻点(number) }
    }

    // MARK: 手势

    private func 拖动中变化(_ value: DragGesture.Value) {
        switch 拖动阶段 {
        case .未定:
            let distance = hypot(value.translation.width, value.translation.height)
            guard distance >= 8 else { return }
            guard abs(value.translation.width) > abs(value.translation.height),
                  let start = layoutIndex(value.startLocation) else {
                拖动阶段 = .忽略
                return
            }
            let number = start + 首话
            拖动中.wrappedValue = true
            switch 模式 {
            case .进度:
                进度 = number
                拖动阶段 = .选择(收集: true, 上一格: number)
            case .收集:
                let target = !收集.包含(number)
                收集.设置(number...number, 已有: target)
                拖动阶段 = .选择(收集: target, 上一格: number)
            }
            选择经过(value.location)
        case .忽略:
            break
        case .选择:
            选择经过(value.location)
        }
    }

    private func 选择经过(_ point: CGPoint) {
        guard case let .选择(target, previous) = 拖动阶段,
              let index = 排列.位置(point, 宽度: 宽度, 数量: 显示数量) else { return }
        let number = index + 首话
        guard number != previous else { return }
        switch 模式 {
        case .进度:
            进度 = number
        case .收集:
            // 滑得快时会跳过几格，中间的也一起改
            收集.设置(min(previous, number)...max(previous, number), 已有: target)
        }
        拖动阶段 = .选择(收集: target, 上一格: number)
    }

    private func 拖动结束(_ value: DragGesture.Value) {
        if 拖动阶段 == .未定, hypot(value.translation.width, value.translation.height) < 8,
           let index = 排列.轻点位置(value.startLocation, 宽度: 宽度, 数量: 显示数量) {
            轻点(index + 首话)
        }
        结束选择()
    }

    private func 结束选择() {
        guard 拖动阶段 != .未定 || 拖动中.wrappedValue else { return }
        拖动阶段 = .未定
        // 等这一次手势在外层（下拉关闭的判断）也结束后再恢复滚动
        Task { @MainActor in 拖动中.wrappedValue = false }
    }

    private func layoutIndex(_ point: CGPoint) -> Int? {
        排列.轻点位置(point, 宽度: 宽度, 数量: 显示数量)
    }

    private func 轻点(_ number: Int) {
        withAnimation(.snappy) {
            switch 模式 {
            case .进度: 进度 = number == 进度 ? number - 1 : number
            case .收集: 收集.切换(number)
            }
        }
    }

    private func 应用输入() {
        guard let value = Int(输入文本.trimmingCharacters(in: .whitespaces)) else { return }
        let count = min(max(value, 0), 上限)
        withAnimation(.snappy) {
            switch 模式 {
            case .进度: 进度 = count
            case .收集: 收集 = count == 0 ? 编号集合() : 编号集合(1...count)
            }
        }
    }
}

struct 进度格子模式选择器: View {
    @Binding var 模式: 进度格子模式

    var body: some View {
        Picker("轻点格子时更改", selection: $模式) {
            Text("观看").tag(进度格子模式.进度)
            Text("已下载").tag(进度格子模式.收集)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 200)
    }
}
