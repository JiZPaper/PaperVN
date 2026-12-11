import Foundation
import SwiftUI
import UIKit
import SafariServices

struct 平台滚动页面<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        List {
            content
        }
        .平台柔和滚动边缘(for: .top)
    }
}

/// 可以多选的 `平台滚动页面`：进入编辑模式（或两指滑动）时每行出现勾选圈。
struct 平台可选择滚动页面<Content: View>: View {
    @Binding var selection: Set<String>
    @Environment(\.editMode) private var editMode
    private let content: Content

    init(selection: Binding<Set<String>>, @ViewBuilder content: () -> Content) {
        _selection = selection
        self.content = content()
    }

    /// iPad 上带选择的 List 不在编辑模式也能单击选中：轻点一行既跳转又被选中，
    /// 返回后这一行一直显示选中背景（有键盘焦点时是强调色实心底）。只在编辑模式里接受选择。
    private var 编辑时选择: Binding<Set<String>> {
        // 两指滑动多选时，系统会在同一次更新里先进入编辑模式再写入选择，所以每次读写时再判断
        let editMode = editMode
        return Binding(
            get: { editMode?.wrappedValue.isEditing == true ? selection : [] },
            set: { if editMode?.wrappedValue.isEditing == true { selection = $0 } }
        )
    }

    var body: some View {
        List(selection: 编辑时选择) {
            content
        }
        .平台柔和滚动边缘(for: .top)
    }
}

struct 平台内容不可用视图: View {
    private let label: AnyView
    private let description: AnyView
    private let actions: AnyView

    init<Label: View, Description: View>(
        @ViewBuilder _ label: () -> Label,
        @ViewBuilder description: () -> Description
    ) {
        self.init(
            label,
            description: description,
            actions: {
                EmptyView()
            }
        )
    }

    init<Label: View, Description: View, Actions: View>(
        @ViewBuilder _ label: () -> Label,
        @ViewBuilder description: () -> Description,
        @ViewBuilder actions: () -> Actions
    ) {
        self.label = AnyView(label())
        self.description = AnyView(description())
        self.actions = AnyView(actions())
    }

    init(
        _ title: LocalizedStringKey,
        systemImage: String,
        description: Text? = nil
    ) {
        self.init(
            {
                Label(title, systemImage: systemImage)
            },
            description: {
                if let description {
                    description
                }
            },
            actions: {
                EmptyView()
            }
        )
    }

    var body: some View {
        ContentUnavailableView {
            if #available(iOS 27.0, *) {
                label.font(.title2.weight(.semibold))
            } else {
                label
            }
        } description: {
            if #available(iOS 27.0, *) {
                description.font(.body)
            } else {
                description
            }
        } actions: {
            actions
        }
    }

    static func search(text: String) -> Self {
        Self(
            {
                Label("未找到结果", systemImage: "magnifyingglass")
            },
            description: {
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("没有符合当前筛选条件的结果。")
                } else {
                    Text("没有与“\(text)”匹配的结果。")
                }
            },
            actions: {
                EmptyView()
            }
        )
    }
}

struct 平台持续加载指示器: View {
    var body: some View {
        ProgressView()
            .controlSize(.small)
    }
}

extension ToolbarItemPlacement {
    static var 平台主操作: ToolbarItemPlacement {
        .topBarTrailing
    }

    static var 平台前导操作: ToolbarItemPlacement {
        .topBarLeading
    }

    /// iOS 27 起固定在尾部：横向栏位置不变，iPhone Duo 纵向栏中紧随导航控件排在顶部。
    static var 平台关闭操作: ToolbarItemPlacement {
        if #available(iOS 27.0, *) {
            return .topBarPinnedTrailing
        }
        return .topBarTrailing
    }

    /// 右上角已有操作时，关闭按钮放在左上角（没有固定版本，前导位置本就紧随导航控件）。
    static var 平台前导关闭操作: ToolbarItemPlacement {
        .topBarLeading
    }
}

nonisolated enum 平台工具栏优先级 {
    case 高
    case 低
}

extension ToolbarContent {
    /// iPhone Duo 纵向栏空间不足时，低优先级项目先收进溢出菜单；更早系统保持默认。
    @ToolbarContentBuilder
    func 平台可见优先级(_ priority: 平台工具栏优先级) -> some ToolbarContent {
        if #available(iOS 27.0, *) {
            switch priority {
            case .高:
                self.visibilityPriority(.high)
            case .低:
                self.visibilityPriority(.low)
            }
        } else {
            self
        }
    }

    /// iPhone Duo 同时有横栏和竖栏时，优先放进侧边竖栏；更早系统保持默认。
    @ToolbarContentBuilder
    func 平台优先纵向栏() -> some ToolbarContent {
        #if canImport(SwiftUI, _version: 8.0.85) // iOS 27.1 SDK（iPhone Duo API）
        if #available(iOS 27.1, *) {
            self.axisBehavior(.verticalPreferred)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

extension View {
    @ViewBuilder
    func 平台标签栏搜索自动激活() -> some View {
        if #available(iOS 26.0, *) {
            self.tabViewSearchActivation(.automatic)
        } else {
            self
        }
    }

    func 平台内联导航标题() -> some View {
        self.navigationBarTitleDisplayMode(.inline)
    }

    func 平台分组列表样式() -> some View {
        self.listStyle(.insetGrouped)
    }

    func 平台Token输入样式() -> some View {
        self
            .textInputAutocapitalization(.never)
            .textContentType(.oneTimeCode)
            .keyboardType(.asciiCapable)
            .submitLabel(.done)
    }

    func 平台导航链接选择样式() -> some View {
        self.pickerStyle(.navigationLink)
    }

    func 平台全屏覆盖<覆盖内容: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> 覆盖内容
    ) -> some View {
        self.fullScreenCover(
            isPresented: isPresented,
            onDismiss: onDismiss,
            content: content
        )
    }

    func 平台近全屏弹窗(dragIndicator: Visibility = .visible) -> some View {
        self
            .presentationDetents([.fraction(0.98)])
            .presentationDragIndicator(dragIndicator)
    }

    func 弹窗缩放转场(sourceID: some Hashable, in namespace: Namespace.ID) -> some View {
        modifier(弹窗滚动关闭保护())
            .navigationTransition(.zoom(sourceID: sourceID, in: namespace))
    }

    @ViewBuilder
    func 平台隐藏导航标题占位(
        _ title: String,
        enabled: Bool = true
    ) -> some View {
        if enabled {
            self.toolbar {
                ToolbarItem(placement: .principal) {
                    Text(verbatim: title)
                        .hidden()
                        .accessibilityHidden(true)
                }
            }
        } else {
            self
        }
    }

    func 平台沉浸导航栏() -> some View {
        self
            .toolbarBackground(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    func 平台横向内容可溢出() -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            self.modifier(iPad横向内容可溢出修饰器())
        } else {
            self
        }
    }

    /// `窄窗口溢出`：iPad 窄窗口（紧凑宽度）里像 iPhone 一样让卡片滑到窗口边缘，而不是停在内容边距里。
    @ViewBuilder
    func 平台横向书架(内容边距: CGFloat = 20, 窄窗口溢出: Bool = false) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            self.modifier(
                iPad横向书架修饰器(horizontalInset: 内容边距, 窄窗口溢出: 窄窗口溢出)
            )
        } else {
            self
        }
    }
}

extension View {
    /// iOS 26 及以上使用柔和滚动边缘效果；更早系统保持默认。
    @ViewBuilder
    func 平台柔和滚动边缘(for edges: Edge.Set) -> some View {
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: edges)
        } else {
            self
        }
    }

    /// iOS 26 及以上隐藏滚动边缘效果；更早系统没有该效果。
    @ViewBuilder
    func 平台隐藏滚动边缘(_ hidden: Bool, for edges: Edge.Set) -> some View {
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectHidden(hidden, for: edges)
        } else {
            self
        }
    }

    /// iOS 26 及以上将内容延伸到安全区域外；更早系统保持默认。
    @ViewBuilder
    func 平台背景延伸效果() -> some View {
        if #available(iOS 26.0, *) {
            self.backgroundExtensionEffect()
        } else {
            self
        }
    }

    /// 读取 iPhone Duo 半折叠时把内屏分开的折叠区域；完全展开、合上或其他设备上为 nil。
    func 沉浸详情折叠区域(读取到 divisionFrame: Binding<CGRect?>) -> some View {
        modifier(沉浸详情折叠区域读取器(divisionFrame: divisionFrame))
    }

    /// 读取页面左右的安全区域（iPhone Duo 合上时的竖向栏）；普通 iPhone 竖屏都是 0。
    func 沉浸详情侧边栏(读取到 sideBar: Binding<沉浸详情侧栏边距>) -> some View {
        // 不能忽略安全区域：延伸进安全区域的视图读到的边距是 0
        onGeometryChange(for: 沉浸详情侧栏边距.self) { proxy in
            沉浸详情侧栏边距(
                leading: proxy.safeAreaInsets.leading,
                trailing: proxy.safeAreaInsets.trailing
            )
        } action: { value in
            sideBar.wrappedValue = value
        }
    }

    /// iOS 26 及以上使用 `safeAreaBar`；更早系统退回 `safeAreaInset`。
    @ViewBuilder
    func 平台安全区域栏<栏内容: View>(
        edge: VerticalEdge,
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> 栏内容
    ) -> some View {
        if #available(iOS 26.0, *) {
            self.safeAreaBar(
                edge: edge,
                alignment: alignment,
                spacing: spacing,
                content: content
            )
        } else {
            self.safeAreaInset(
                edge: edge,
                alignment: alignment,
                spacing: spacing,
                content: content
            )
        }
    }
}

extension View {
    /// iOS 26 起底部搜索框会悬浮在键盘上方，键盘安全区只把底部栏托到键盘顶部，
    /// 需要再让出搜索框的高度；更早系统的搜索框在顶部，不需要额外避让。
    @ViewBuilder
    func 平台键盘搜索栏避让(_ clearance: Binding<CGFloat>) -> some View {
        if #available(iOS 26.0, *) {
            self.键盘搜索栏避让(clearance)
        } else {
            self
        }
    }

    private func 键盘搜索栏避让(_ clearance: Binding<CGFloat>) -> some View {
        self
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIResponder.keyboardWillShowNotification
                )
            ) { notification in
                更新键盘搜索栏避让(clearance, isVisible: true, notification: notification)
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIResponder.keyboardWillHideNotification
                )
            ) { notification in
                更新键盘搜索栏避让(clearance, isVisible: false, notification: notification)
            }
    }
}

private func 更新键盘搜索栏避让(
    _ clearance: Binding<CGFloat>,
    isVisible: Bool,
    notification: Notification
) {
    let duration = (
        notification.userInfo?[
            UIResponder.keyboardAnimationDurationUserInfoKey
        ] as? NSNumber
    )?.doubleValue ?? 0.25

    withAnimation(.easeInOut(duration: max(duration, 0.22))) {
        clearance.wrappedValue = isVisible ? 64 : 0
    }
}

extension Color {
    static var 平台系统背景: Color {
        Color(uiColor: .systemBackground)
    }

    static var 平台分组背景: Color {
        Color(uiColor: .systemGroupedBackground)
    }

    static var 平台次级分组背景: Color {
        Color(uiColor: .secondarySystemGroupedBackground)
    }
}

private struct 平台卡片容器修饰器: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    let background: Color
    let stroke: Color
    let cornerRadius: CGFloat
    let lightModeShadowOpacity: Double
    let shadowRadius: CGFloat
    let shadowY: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: cornerRadius,
            style: .continuous
        )
        let decoratedContent = content
            .background(background, in: shape)
            .clipShape(shape)
            .overlay {
                shape.stroke(stroke, lineWidth: 0.5)
            }

        if colorScheme == .light, lightModeShadowOpacity > 0 {
            decoratedContent.shadow(
                color: .black.opacity(lightModeShadowOpacity),
                radius: shadowRadius,
                y: shadowY
            )
        } else {
            decoratedContent
        }
    }
}

extension View {
    func 平台卡片容器(
        background: Color,
        stroke: Color,
        cornerRadius: CGFloat,
        lightModeShadowOpacity: Double,
        shadowRadius: CGFloat,
        shadowY: CGFloat
    ) -> some View {
        modifier(
            平台卡片容器修饰器(
                background: background,
                stroke: stroke,
                cornerRadius: cornerRadius,
                lightModeShadowOpacity: lightModeShadowOpacity,
                shadowRadius: shadowRadius,
                shadowY: shadowY
            )
        )
    }
}

private struct 弹窗滚动关闭保护: ViewModifier {
    func body(content: Content) -> some View {
        content.background { 弹窗触摸观察器().allowsHitTesting(false) }
    }
}

/// 根据单指在弹窗里的实时轨迹，判断交互关闭是否属于误触。
/// 只放行：
/// 1. 沿返回方向的横向侧滑（LTR 为从左向右，RTL 为从右向左）；
/// 2. 列表在顶部（或非滚动区）的竖向下拉。
/// 拦截：
/// 1. 反方向横向滑动（如 LTR 从右向左划）；
/// 2. 竖向上滑（iOS 26 及以上近全屏缩放弹窗上滑内容会误触发关闭）；
/// 3. 列表原本不在顶部、或途中曾离开顶部 / 明显上滑后的竖向下拉。
nonisolated enum 弹窗拖动判定 {
    case 无触摸
    case 跟踪(
        起点: CGPoint,
        最后位置: CGPoint,
        起于顶部: Bool,
        曾离开顶部: Bool,
        曾竖向上滑: Bool,
        起于前导边缘: Bool,
        从右到左布局: Bool = false
    )

    mutating func 移到(_ point: CGPoint, 已离开顶部: Bool = false) {
        guard case .跟踪(
            let 起点,
            _,
            let 起于顶部,
            let 曾离开顶部,
            let 曾竖向上滑,
            let 起于前导边缘,
            let 从右到左布局
        ) = self else { return }

        let dx = abs(point.x - 起点.x)
        let dy = point.y - 起点.y
        // 只有明确向上拖动一段距离才记为“曾竖向上滑”，过滤侧滑起步时的竖向抖动。
        let 新曾竖向上滑 = 曾竖向上滑 || (-dy >= 16 && -dy > dx * 1.5)
        self = .跟踪(
            起点: 起点,
            最后位置: point,
            起于顶部: 起于顶部,
            曾离开顶部: 曾离开顶部 || 已离开顶部,
            曾竖向上滑: 新曾竖向上滑,
            起于前导边缘: 起于前导边缘,
            从右到左布局: 从右到左布局
        )
    }

    /// 每次系统询问时按当前实时位移判断，不在起步几像素处永久锁死方向，
    /// 避免侧滑起步带轻微竖向抖动或斜角时被误判为竖向拖动。
    func 应拦截关闭(手指当前位置 当前: CGPoint?, 当前已离开顶部: Bool = false) -> Bool {
        guard case .跟踪(
            let 起点,
            let 最后位置,
            let 起于顶部,
            let 曾离开顶部,
            let 曾竖向上滑,
            let 起于前导边缘,
            let 从右到左布局
        ) = self else { return false }

        let 位置 = 当前 ?? 最后位置
        let 返回位移 = 从右到左布局 ? (起点.x - 位置.x) : (位置.x - 起点.x)
        let 横向距离 = abs(返回位移)
        let dy = 位置.y - 起点.y
        let 竖向距离 = abs(dy)

        // 起步位移太小（尤其是前导边缘触摸）时不拦，先交给系统判断侧滑。
        let 最小位移: CGFloat = 起于前导边缘 ? 12 : 2
        guard max(横向距离, 竖向距离) >= 最小位移 else { return false }

        // 横向为主时：只放行返回方向（LTR 从左向右，RTL 从右向左），拦截反方向横向滑动。
        let 竖向倍率: CGFloat = 起于前导边缘 ? 2.0 : 1.0
        if 竖向距离 <= 横向距离 * 竖向倍率 {
            return 返回位移 < 0
        }

        if dy < 0 {
            return true
        }
        return !起于顶部 || 曾离开顶部 || 当前已离开顶部 || 曾竖向上滑
    }
}

/// 弹窗的展示代理：在系统询问“能否关闭”时同步作答，其余回调原样转发给 SwiftUI 自己的代理。
/// 每个展示控制器只有一个实例，滚动保护与“尝试关闭”回调共用，不会互相包裹。
private final class 弹窗关闭代理: NSObject, UISheetPresentationControllerDelegate {
    private static var 关联键: UInt8 = 0

    // 只在主线程由 UIKit 读写；转发方法按 NSObject 要求声明为 nonisolated。
    nonisolated(unsafe) weak var 原代理: UIAdaptivePresentationControllerDelegate?
    var 拦截关闭: () -> Bool = { false }
    var 尝试关闭: (() -> Void)?

    /// 取得（必要时安装）该展示控制器的代理；SwiftUI 若换回自己的代理，会重新接上。
    static func 代理(for presentation: UIPresentationController) -> 弹窗关闭代理 {
        let 代理 = objc_getAssociatedObject(presentation, &关联键) as? 弹窗关闭代理 ?? {
            let 新代理 = 弹窗关闭代理()
            objc_setAssociatedObject(presentation, &关联键, 新代理, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            return 新代理
        }()
        if presentation.delegate !== 代理 {
            代理.原代理 = presentation.delegate
            presentation.delegate = 代理
        }
        return 代理
    }

    static func 展示控制器(of controller: UIViewController) -> UIPresentationController? {
        var root = controller
        while let parent = root.parent { root = parent }
        guard root.presentingViewController != nil else { return nil }
        return root.presentationController
    }

    func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
        if 拦截关闭() { return false }
        return 原代理?.presentationControllerShouldDismiss?(presentationController) ?? true
    }

    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        // 被滚动保护拦下的不算用户想关闭，不弹放弃更改等提示。
        guard !拦截关闭() else { return }
        原代理?.presentationControllerDidAttemptToDismiss?(presentationController)
        尝试关闭?()
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || (原代理?.responds(to: selector) ?? false)
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
        if let 原代理, 原代理.responds(to: selector) { return 原代理 }
        return super.forwardingTarget(for: selector)
    }
}

private struct 弹窗触摸观察器: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> 观察控制器 { 观察控制器() }

    func updateUIViewController(_ controller: 观察控制器, context: Context) {}

    static func dismantleUIViewController(_ controller: 观察控制器, coordinator: ()) {
        controller.观察.view?.removeGestureRecognizer(controller.观察)
    }

    final class 观察控制器: UIViewController {
        let 观察 = 内容触摸()

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            安装观察()
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent != nil { 安装观察() }
        }

        private func 安装观察() {
            guard let presentation = 弹窗关闭代理.展示控制器(of: self),
                  let content = presentation.presentedViewController.viewIfLoaded else { return }
            观察.展示控制器 = presentation
            观察.接上代理()
            if 观察.view !== content { content.addGestureRecognizer(观察) }
        }
    }

    // 始终只观察原始触摸，不识别为拖动，也不改变 List、ScrollView 或转场手势之间的优先级。
    // 是否允许关闭直接由系统向代理同步询问，不经过 SwiftUI 状态，避免第一下拉被延迟的解锁吞掉。
    final class 内容触摸: UIGestureRecognizer {
        private struct 弱滚动视图 {
            weak var value: UIScrollView?
        }

        weak var 展示控制器: UIPresentationController?
        private var 手指: UITouch?
        private var 抬手时刻: TimeInterval?
        private var 跟踪滚动视图: [弱滚动视图] = []
        private var 判定 = 弹窗拖动判定.无触摸

        private var 边缘侧滑进行中: Bool {
            view?.gestureRecognizers?.contains { 手势 in
                手势 is UIScreenEdgePanGestureRecognizer &&
                    (手势.state == .began || 手势.state == .changed || 手势.state == .ended)
            } == true
        }

        private var 当前已离开顶部: Bool {
            跟踪滚动视图.contains { $0.value.map(Self.已离开顶部) == true }
        }

        var 应拦截关闭: Bool {
            if 边缘侧滑进行中 { return false }
            // 抬手后短暂保留判定以覆盖系统的“尝试关闭”回调，超时后失效，
            // 避免之后轻点弹窗外部遮罩或顶部手柄关闭时被上一次滑动的残留状态拦下。
            if 手指 == nil,
               let 抬手时刻,
               ProcessInfo.processInfo.systemUptime - 抬手时刻 > 0.5 {
                return false
            }
            return 判定.应拦截关闭(
                手指当前位置: 手指.flatMap { $0.window.map($0.location(in:)) },
                当前已离开顶部: 当前已离开顶部
            )
        }

        override init(target: Any?, action: Selector?) {
            super.init(target: target, action: action)
            cancelsTouchesInView = false
            delaysTouchesBegan = false
            delaysTouchesEnded = false
        }

        func 接上代理() {
            guard let 展示控制器 else { return }
            弹窗关闭代理.代理(for: 展示控制器).拦截关闭 = { [weak self] in self?.应拦截关闭 ?? false }
        }

        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            // 多指触摸（如双指捏合关闭）不拦截。
            if (event.allTouches?.count ?? touches.count) > 1 || 手指 != nil {
                判定 = .无触摸
                跟踪滚动视图 = []
                抬手时刻 = nil
                state = .failed
                return
            }
            guard let touch = touches.first else { return }
            var current = touch.view
            var 竖向滚动视图: [UIScrollView] = []
            var 在顶部 = true
            while let v = current {
                if v is UINavigationBar || v is UIToolbar { break }
                if let scroll = v as? UIScrollView, scroll.isScrollEnabled, Self.可竖向滚动(scroll) {
                    竖向滚动视图.append(scroll)
                    if Self.已离开顶部(scroll) {
                        在顶部 = false
                    }
                }
                if v === view { break }
                current = v.superview
            }
            接上代理()
            手指 = touch
            抬手时刻 = nil
            跟踪滚动视图 = 竖向滚动视图.map(弱滚动视图.init)
            let 起点 = touch.location(in: touch.window)
            let 从右到左 = view?.effectiveUserInterfaceLayoutDirection == .rightToLeft
            // 仅把返回方向的前导边缘（LTR 为左边缘、RTL 为右边缘）视作侧滑边缘；
            // 使用弹窗自身视图坐标，兼容近全屏弹窗的左右留边及 iPad 居中弹窗。
            let 起于前导边缘: Bool = {
                guard let view else { return false }
                let localX = touch.location(in: view).x
                return 从右到左 ? localX > view.bounds.width - 44 : localX < 44
            }()
            判定 = .跟踪(
                起点: 起点,
                最后位置: 起点,
                起于顶部: 在顶部,
                曾离开顶部: !在顶部,
                曾竖向上滑: false,
                起于前导边缘: 起于前导边缘,
                从右到左布局: 从右到左
            )
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            if (event.allTouches?.count ?? touches.count) > 1 {
                判定 = .无触摸
                跟踪滚动视图 = []
                抬手时刻 = nil
                state = .failed
                return
            }
            guard let touch = 手指, touches.contains(touch) else { return }
            判定.移到(touch.location(in: touch.window), 已离开顶部: 当前已离开顶部)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            if let 手指, touches.contains(手指) {
                判定.移到(手指.location(in: 手指.window), 已离开顶部: 当前已离开顶部)
                state = .failed
            }
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            state = .failed
        }

        override func reset() {
            super.reset()
            // 短暂保留本次判定：系统在抬手后才回调“尝试关闭”，届时仍需知道这次拖动是否起于列表中部。
            if 手指 != nil {
                抬手时刻 = ProcessInfo.processInfo.systemUptime
            }
            手指 = nil
        }

        private static func 已离开顶部(_ scroll: UIScrollView) -> Bool {
            scroll.contentOffset.y + scroll.adjustedContentInset.top > 1
        }

        /// 排除仅横向滚动的容器（如横向书架），避免影响其内部交互。
        private static func 可竖向滚动(_ scroll: UIScrollView) -> Bool {
            if scroll.alwaysBounceVertical { return true }
            let visibleHeight = scroll.bounds.height
                - scroll.adjustedContentInset.top
                - scroll.adjustedContentInset.bottom
            if scroll.contentSize.height > visibleHeight + 1 { return true }
            let visibleWidth = scroll.bounds.width
                - scroll.adjustedContentInset.left
                - scroll.adjustedContentInset.right
            let 纯横向 = scroll.alwaysBounceHorizontal || scroll.contentSize.width > visibleWidth + 1
            return !纯横向
        }
    }
}

extension View {
    /// 弹窗因 interactiveDismissDisabled 无法下拉关闭、而用户确实尝试下拉关闭时调用。
    /// 是否算作“尝试关闭”由系统判定：列表未滚到顶部时的滚动不会触发。
    func 弹窗尝试关闭时(_ action: @escaping () -> Void) -> some View {
        background { 弹窗尝试关闭观察器(action: action).allowsHitTesting(false) }
    }
}

private struct 弹窗尝试关闭观察器: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context: Context) -> 观察控制器 { 观察控制器() }

    func updateUIViewController(_ controller: 观察控制器, context: Context) {
        controller.action = action
        controller.接上代理()
    }

    final class 观察控制器: UIViewController {
        var action: () -> Void = {}

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        private let 手柄点按 = UITapGestureRecognizer()
        private let 手柄点按代理 = 同时识别代理()

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            接上代理()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            // 系统手柄在弹窗出现后才放进容器视图。
            安装手柄点按()
        }

        func 接上代理() {
            guard let presentation = 弹窗关闭代理.展示控制器(of: self) else { return }
            弹窗关闭代理.代理(for: presentation).尝试关闭 = { [weak self] in self?.action() }
        }

        /// 有未保存更改时弹窗禁止交互关闭，系统会静默忽略对顶部手柄的点按；此时按“尝试关闭”处理。
        private func 安装手柄点按() {
            guard 手柄点按.view == nil,
                  let presentation = 弹窗关闭代理.展示控制器(of: self),
                  let container = presentation.containerView,
                  let 手柄 = Self.查找手柄(in: container) else { return }
            手柄点按.cancelsTouchesInView = false
            手柄点按.delegate = 手柄点按代理
            手柄点按.addTarget(self, action: #selector(点按手柄))
            手柄.addGestureRecognizer(手柄点按)
        }

        @objc private func 点按手柄() {
            guard let presentation = 弹窗关闭代理.展示控制器(of: self),
                  presentation.presentedViewController.isModalInPresentation else { return }
            action()
        }

        /// 手柄是系统私有视图，只按类名识别，不调用任何私有接口；找不到时不做任何事。
        private static func 查找手柄(in view: UIView) -> UIView? {
            if NSStringFromClass(type(of: view)).contains("Grabber") { return view }
            for subview in view.subviews {
                if let 手柄 = 查找手柄(in: subview) { return 手柄 }
            }
            return nil
        }
    }

    final class 同时识别代理: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}

private struct iPad横向内容可溢出修饰器: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @ViewBuilder
    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            content.scrollClipDisabled()
        } else {
            content
        }
    }
}

extension EnvironmentValues {
    /// iPad 横向书架在左边额外延伸的距离：所在页面铺到悬浮 Sidebar 下面、内容再留白避开时（Today），
    /// 书架延伸到 Sidebar 下面，卡片滑过去时才不会在留白边缘被卸载。
    @Entry var 横向书架前导延伸: CGFloat = 0
}

private struct iPad横向书架修饰器: ViewModifier {
    let horizontalInset: CGFloat
    let 窄窗口溢出: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.横向书架前导延伸) private var 前导延伸

    @ViewBuilder
    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            content
                .padding(.horizontal, -horizontalInset)
                .padding(.leading, -前导延伸)
                .contentMargins(
                    .leading,
                    horizontalInset + 前导延伸,
                    for: .scrollContent
                )
                .contentMargins(
                    .trailing,
                    horizontalInset,
                    for: .scrollContent
                )
                .scrollClipDisabled()
                .ignoresSafeArea(.container, edges: .horizontal)
        } else if 窄窗口溢出 {
            // 与 iPhone 相同
            content
                .padding(.horizontal, -horizontalInset)
                .contentMargins(.horizontal, horizontalInset, for: .scrollContent)
                .scrollClipDisabled()
        } else {
            content
        }
    }
}

struct 内置Safari浏览器: View {
    let url: URL

    @EnvironmentObject private var parentalControls: 家长控制中心

    var body: some View {
        if parentalControls.allowsExternalURL(url) {
            browserContent
        } else {
            平台内容不可用视图(
                "链接已受限",
                systemImage: "shield.lefthalf.filled",
                description: Text("家长控制生效期间不能打开此站点。")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var browserContent: some View {
        Safari浏览器控制器(url: url)
            .ignoresSafeArea()
    }
}

private struct Safari浏览器控制器: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let viewController = SFSafariViewController(url: url)
        viewController.dismissButtonStyle = .close
        return viewController
    }

    func updateUIViewController(
        _ uiViewController: SFSafariViewController,
        context: Context
    ) {}
}

/// 沉浸详情页左右的安全区域。封面横向铺满整个屏幕，下拉展开时要在两侧栏之间的内容区域居中。
nonisolated struct 沉浸详情侧栏边距: Equatable, Sendable {
    var leading: CGFloat = 0
    var trailing: CGFloat = 0

    var 存在: Bool { leading > 0 || trailing > 0 }
    /// 两侧栏的总宽度，展开封面的可用宽度要扣掉。
    var 宽度: CGFloat { leading + trailing }
    /// 内容区域中心相对整个屏幕中心的横向偏移。
    var 居中偏移: CGFloat { (leading - trailing) / 2 }
}

private struct 沉浸详情折叠区域读取器: ViewModifier {
    @Binding var divisionFrame: CGRect?

    func body(content: Content) -> some View {
        #if canImport(SwiftUI, _version: 8.0.85) // iOS 27.1 SDK（iPhone Duo API）
        if #available(iOS 27.1, *) {
            content
                .onGeometryChange(for: CGRect?.self) { proxy in
                    proxy.reservedRegions(kind: .division)
                        .first(where: \.isActive)?
                        .frame
                } action: { frame in
                    divisionFrame = frame
                }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// 工具栏里独占一个玻璃按钮的图标标签。
/// SwiftUI 按图标的实际宽度再加左右各 6pt 排版，square.and.pencil、info.circle 这类偏宽的符号会把玻璃按钮撑成 47×44 的椭圆；
/// 图标宽度限制成和高度一样的 24pt，按钮就是 44×44 的正圆。
struct 工具栏圆形图标标签: View {
    private let title: Text
    private let systemImage: String

    init(_ title: LocalizedStringKey, systemImage: String) {
        self.title = Text(title)
        self.systemImage = systemImage
    }

    /// 已经本地化好的文字；和系统 Label 一样让字面量优先走本地化的版本
    @_disfavoredOverload
    init(_ title: String, systemImage: String) {
        self.title = Text(verbatim: title)
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            title
        } icon: {
            Image(systemName: systemImage)
                .frame(width: 24)
        }
    }
}

#if DEBUG
#Preview("缩放弹窗滚动与关闭") {
    @Previewable @State var 显示 = false
    @Previewable @State var 启用滚动保护 = true
    @Previewable @Namespace var 转场
    VStack {
        Toggle(isOn: $启用滚动保护) {
            Text(verbatim: "启用滚动保护")
        }
        Button("显示页面") { 显示 = true }
            .matchedTransitionSource(id: "preview", in: 转场)
    }
    .padding()
    .sheet(isPresented: $显示) {
        let 列表 = NavigationStack {
            List(1...40, id: \.self) { index in
                Text(verbatim: "第\(index)行")
            }
            .navigationTitle("更多信息")
            .navigationBarTitleDisplayMode(.inline)
        }
        .平台近全屏弹窗()
        if 启用滚动保护 {
            列表.弹窗缩放转场(sourceID: "preview", in: 转场)
        } else {
            列表.navigationTransition(.zoom(sourceID: "preview", in: 转场))
        }
    }
}

#Preview("工具栏圆形图标按钮") {
    NavigationStack {
        Text("宽图标的工具栏按钮也是正圆")
            .foregroundStyle(.secondary)
            .navigationTitle("作品详情")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {} label: { 工具栏圆形图标标签("编辑", systemImage: "square.and.pencil") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {} label: { 工具栏圆形图标标签("更多信息", systemImage: "info.circle") }
                }
            }
    }
}
#endif
