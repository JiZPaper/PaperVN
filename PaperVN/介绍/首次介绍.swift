import SwiftUI

/// 第一次打开App时先欢迎，再完成几项基本设置。
/// 每一页都和设置中的类别页面相同：第一组是类别介绍，设置直接用设置中原有的分区，改动立即生效。
struct 首次介绍页面: View {
    private enum 步骤: CaseIterable {
        case 欢迎, 显示类型, 语言与地区, 账户, Today
    }

    let onFinish: () -> Void
    @State private var 序号 = 0

    var body: some View {
        介绍分页(页面: 步骤.allCases, 序号: $序号, onFinish: onFinish) { step in
            Group {
                内容(step)
            }
            // 列表在页数指示和继续按钮下面渐渐淡出，不会和底栏叠在一起
            .介绍底部淡出()
            #if os(iOS)
            .modifier(固定列表左右边距(边距: 列表左右边距))
            #endif
        }
        #if os(iOS)
        .background { 系统布局边距读取(边距: $列表左右边距) }
        #endif
    }

    #if os(iOS)
    /// 列表静止时从弹窗继承的左右边距。翻页滑入、滑出的列表离开了弹窗的边距区域，
    /// 会退回更窄的边距，内容先变宽，停下后才收窄回来，所以每页都固定使用这个值。
    @State private var 列表左右边距: CGFloat?
    #endif

    @ViewBuilder
    private func 内容(_ step: 步骤) -> some View {
        switch step {
        case .欢迎:
            欢迎页()
        case .显示类型:
            引导页面(
                标题: "显示类型",
                说明: "选择要搜索的作品类型，至少保留一种。之后可以在“账户与设置”>“搜索”中更改。",
                图标: "magnifyingglass"
            ) {
                显示类型设置区()
            }
        case .语言与地区:
            引导页面(
                标题: "语言与地区",
                说明: "选择作品标题的显示语言。如果想同时看到原名或译名，可以再选一种副标题语言。",
                图标: "globe"
            ) {
                Section("预览") {
                    标题预览()
                }
                作品标题设置区()
            }
        case .账户:
            #if os(iOS)
            首次介绍账户页面()
            #else
            Mac账户设置()
            #endif
        case .Today:
            引导页面(
                标题: "Today",
                说明: "在“今日更新”中查看资料库里今天发售或播出的作品，还可以查看放送表和最近活动。选择要在Today中显示的栏目。",
                图标: "newspaper.fill"
            ) {
                Today模块显示设置区()
            }
        }
    }
}

// MARK: - 页面结构

/// 第一页：与设置中的类别介绍相同的排版，图标换成App图标。
private struct 欢迎页: View {
    var body: some View {
        #if os(iOS)
        平台滚动页面 { Section { 欢迎介绍 } }
            .平台分组列表样式()
            .平台柔和滚动边缘(for: .top)
        #else
        Form { Section { 欢迎介绍 } }
            .formStyle(.grouped)
        #endif
    }

    private var 欢迎介绍: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image("PaperVNAppIcon")
                .resizable()
                .scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("欢迎使用PaperVN")
                    .font(.title2)
                    .bold()
                Text("开始之前，先完成几项基本设置。这些设置之后都可以在“账户与设置”中更改。")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

#if os(iOS)
private struct 固定列表左右边距: ViewModifier {
    let 边距: CGFloat?

    func body(content: Content) -> some View {
        if let 边距 {
            content.contentMargins(.horizontal, 边距, for: .scrollContent)
        } else {
            content
        }
    }
}

/// 放在不参与翻页的外层，读出所在视图控制器的布局边距，也就是列表静止时继承的左右边距。
private struct 系统布局边距读取: UIViewRepresentable {
    @Binding var 边距: CGFloat?

    func makeUIView(context: Context) -> 边距视图 {
        let view = 边距视图()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: 边距视图, context: Context) {
        view.边距变化 = { 新边距 in
            if 边距 != 新边距 { 边距 = 新边距 }
        }
        view.报告()
    }

    final class 边距视图: UIView {
        var 边距变化: ((CGFloat) -> Void)?

        override func layoutSubviews() {
            super.layoutSubviews()
            报告()
        }

        func 报告() {
            guard window != nil else { return }
            var responder: UIResponder? = self
            while let current = responder, !(current is UIViewController) { responder = current.next }
            guard let controller = responder as? UIViewController else { return }
            let 边距 = controller.view.directionalLayoutMargins.leading
            DispatchQueue.main.async { [weak self] in self?.边距变化?(边距) }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            报告()
        }
    }
}
#endif

/// 与设置中的各个类别页面相同：第一组是类别介绍，下面直接放示例或设置中原有的分区。
private struct 引导页面<Content: View>: View {
    let 标题: LocalizedStringKey
    let 说明: LocalizedStringKey
    let 图标: String
    var 颜色: Color = .gray
    @ViewBuilder let content: Content

    var body: some View {
        #if os(iOS)
        平台滚动页面 {
            Section { 类别介绍 }
            content
        }
        .平台分组列表样式()
        .平台柔和滚动边缘(for: .top)
        #else
        Form {
            Section { 类别介绍 }
            content
        }
        .formStyle(.grouped)
        #endif
    }

    @ViewBuilder
    private var 类别介绍: some View {
        #if os(iOS)
        设置类别介绍(title: 标题, description: 说明, systemImage: 图标, color: 颜色)
        #else
        文字介绍(图标: Image(systemName: 图标).font(.title).foregroundStyle(颜色))
        #endif
    }

    #if os(macOS)
    /// 与“设置类别介绍”相同的排版：图标下面是标题和说明。
    private func 文字介绍(图标: some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            图标
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(标题)
                    .font(.title2)
                    .bold()
                Text(说明)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
    #endif
}
