import ObjectiveC
import UIKit

// iPadOS 27 起，TabView(.sidebarAdaptable) 的 Sidebar 改为贴边、不再悬浮。
// 系统没有公开 API 改回来，这里改 UIKit 的私有实现，恢复 iPadOS 26 的样子
// （依据 iOS 27.2 模拟器 UIKitCore 反汇编和运行时检查）：
//
// - 悬浮：`-[_UITabOutlineView setPreferredStyle:]` 样式为 1 时，实际样式取
//   `_UIFloatingTabBarPlatformMetrics.supportsFloatingSidebar`；iOS 27 的 Glass 度量把它固定设为 NO，
//   而且 UIKit 已经没有地方调用 setPreferredStyle:，所以在 `initWithSidebar:` 之后自己调用。
// - 边距：悬浮样式下 `-[_UITabContainerView _updateSidebarViewFrame]` 用
//   `_UISidebarPlatformMetrics.platterInsets` 与安全区域取较大值内缩；iOS 27 的 platterInsets 全是 0。
// - 圆角：悬浮样式的圆角取自视图本身的 cornerConfiguration（`contentCornerRadii` 读 layer.cornerRadii）。
//   UIKit 在 `updateCornerConfiguration` 里设成下限为 0 的同心圆角，离屏幕圆角远的三个角会变成直角；
//   而且 `-[UITabBarControllerSidebar _sidebarViewForEditing:]` 会在初始化后再调用一次，
//   所以包住 `updateCornerConfiguration`，在它之后加上下限。
// - 右上角按钮：`-[_UITabOutlineView _updateEditBarButtonItem]` 设置的导航栏按钮在 iOS 27 自带玻璃底板，
//   悬浮的 Sidebar 本身已是玻璃，设 `hidesSharedBackground` 去掉。
//
// 必须在 Sidebar 创建前调用。私有符号不存在时静默跳过，界面保持系统默认。
// 系统更新后若失效，先按上面的函数名重新核对反汇编。

enum 悬浮Sidebar {
    /// Sidebar 四周与窗口边缘的距离（安全区域更大时以安全区域为准）
    static let 边距: CGFloat = 8
    /// 四个角的最小圆角半径（靠近屏幕圆角时按同心圆角取更大的值）
    static let 圆角最小半径: CGFloat = 24

    private static var 已应用 = false

    @MainActor
    static func 应用() {
        guard #available(iOS 27.0, *),
              UIDevice.current.userInterfaceIdiom == .pad,
              !已应用
        else { return }
        已应用 = true

        let 总是开启 = imp_implementationWithBlock(
            { (_: AnyObject) -> Bool in true } as @convention(block) (AnyObject) -> Bool
        )
        替换(类名: "_UIFloatingTabBarPlatformMetrics", 方法名: "supportsFloatingSidebar", 实现: 总是开启)

        let 边距 = 边距
        替换(
            类名: "_UISidebarPlatformMetrics",
            方法名: "platterInsets",
            实现: imp_implementationWithBlock(
                { (_: AnyObject) -> UIEdgeInsets in
                    UIEdgeInsets(top: 边距, left: 边距, bottom: 边距, right: 边距)
                } as @convention(block) (AnyObject) -> UIEdgeInsets
            )
        )

        创建后设为悬浮样式()

        guard let 侧栏类 = NSClassFromString("_UITabOutlineView") else { return }
        在原实现之后(类: 侧栏类, 方法名: "updateCornerConfiguration") { 视图 in
            视图.cornerConfiguration = .uniformCorners(
                radius: .containerConcentric(minimum: 圆角最小半径)
            )
            设置列表滚动(视图)
        }
        在原实现之后(类: 侧栏类, 方法名: "_updateEditBarButtonItem") { 视图 in
            隐藏导航栏按钮玻璃底板(视图)
        }
        在原实现之后(类: 侧栏类, 方法名: "_createViewHierarchy") { 视图 in
            设置列表滚动(视图)
        }
        关闭键盘焦点(侧栏类)
    }

    /// 有键盘焦点时选中项会变成强调色实心底（UIKit 内部写死，没有开关）；不让 Sidebar 获得焦点后
    /// 始终是系统的灰色选中样式。代价是接键盘时不能用方向键在 Sidebar 里移动。
    /// 公开的 `allowsFocus` 会被 `-[_UITabOutlineView collectionView:canFocusItemAtIndexPath:]`
    /// （非编辑状态一律返回 YES）盖掉，所以改这个代理方法；编辑 Sidebar 时保持原样。
    private static func 关闭键盘焦点(_ 类: AnyClass) {
        let 选择器 = NSSelectorFromString("collectionView:canFocusItemAtIndexPath:")
        guard let 方法 = class_getInstanceMethod(类, 选择器) else { return }
        typealias 函数 = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?) -> Bool
        let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
        let 新实现: @convention(block) (AnyObject, AnyObject?, AnyObject?) -> Bool = {
            自身, 列表, 位置 in
            // 原实现读的是 _UITabOutlineView 自己的 isEditing
            let 编辑中 = (自身 as? NSObject)?.value(forKey: "editing") as? Bool ?? false
            return 编辑中 ? 原实现(自身, 选择器, 列表, 位置) : false
        }
        method_setImplementation(方法, imp_implementationWithBlock(新实现))
    }

    @MainActor
    private static func 设置列表滚动(_ 视图: UIView) {
        guard let 列表 = 查找(UICollectionView.self, 在: 视图, 剩余层数: 4) else { return }
        // 内容一屏放得下时不能拖动；放不下（窗口很矮、字体很大）时仍可滚动
        列表.alwaysBounceVertical = false
        // 顶部用柔和的边缘效果，不要硬模糊
        列表.topEdgeEffect.style = .soft
    }

    /// 包住 `-[_UITabOutlineView initWithSidebar:]`，初始化完成后调用 `setPreferredStyle:(1)`
    private static func 创建后设为悬浮样式() {
        guard let 类 = NSClassFromString("_UITabOutlineView") else { return }
        let 初始化选择器 = NSSelectorFromString("initWithSidebar:")
        let 样式选择器 = NSSelectorFromString("setPreferredStyle:")
        guard let 初始化方法 = class_getInstanceMethod(类, 初始化选择器),
              let 样式方法 = class_getInstanceMethod(类, 样式选择器)
        else { return }

        // init 会消耗 self 并返回 +1 的对象，用 Unmanaged 原样传递，避免 ARC 多做一次 retain/release
        typealias 初始化函数 = @convention(c) (
            Unmanaged<AnyObject>, Selector, AnyObject?
        ) -> Unmanaged<AnyObject>?
        typealias 样式函数 = @convention(c) (AnyObject, Selector, Int) -> Void
        let 原初始化 = unsafeBitCast(
            method_getImplementation(初始化方法),
            to: 初始化函数.self
        )
        let 设置样式 = unsafeBitCast(
            method_getImplementation(样式方法),
            to: 样式函数.self
        )

        let 新初始化: @convention(block) (
            Unmanaged<AnyObject>, AnyObject?
        ) -> Unmanaged<AnyObject>? = { 自身, 侧栏 in
            let 结果 = 原初始化(自身, 初始化选择器, 侧栏)
            if let 结果 {
                设置样式(结果.takeUnretainedValue(), 样式选择器, 1)
            }
            return 结果
        }
        method_setImplementation(
            初始化方法,
            imp_implementationWithBlock(新初始化)
        )
    }

    @MainActor
    private static func 隐藏导航栏按钮玻璃底板(_ 视图: UIView) {
        guard let 导航栏 = 查找(UINavigationBar.self, 在: 视图, 剩余层数: 4),
              let 项目 = 导航栏.topItem
        else { return }
        for 按钮 in (项目.leftBarButtonItems ?? []) + (项目.rightBarButtonItems ?? [])
        where !按钮.hidesSharedBackground {
            按钮.hidesSharedBackground = true
        }
    }

    /// 广度优先找第一个指定类型的子视图
    @MainActor
    private static func 查找<视图类型: UIView>(
        _ 类型: 视图类型.Type,
        在 视图: UIView,
        剩余层数: Int
    ) -> 视图类型? {
        for 子视图 in 视图.subviews {
            if let 找到 = 子视图 as? 视图类型 { return 找到 }
        }
        guard 剩余层数 > 0 else { return nil }
        for 子视图 in 视图.subviews {
            if let 找到 = 查找(类型, 在: 子视图, 剩余层数: 剩余层数 - 1) { return 找到 }
        }
        return nil
    }

    /// 无参数、无返回值的实例方法：先调用原实现，再执行 `后续`。
    /// 方法继承自父类时只给这个类加覆盖，不影响父类。
    private static func 在原实现之后(
        类: AnyClass,
        方法名: String,
        后续: @escaping @MainActor (UIView) -> Void
    ) {
        let 选择器 = NSSelectorFromString(方法名)
        guard let 方法 = class_getInstanceMethod(类, 选择器) else { return }
        typealias 函数 = @convention(c) (AnyObject, Selector) -> Void
        let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
        let 新实现 = imp_implementationWithBlock(
            { (自身: AnyObject) in
                原实现(自身, 选择器)
                guard let 视图 = 自身 as? UIView else { return }
                MainActor.assumeIsolated { 后续(视图) }
            } as @convention(block) (AnyObject) -> Void
        )
        if !class_addMethod(类, 选择器, 新实现, method_getTypeEncoding(方法)) {
            method_setImplementation(方法, 新实现)
        }
    }

    private static func 替换(类名: String, 方法名: String, 实现: IMP) {
        guard let 类 = NSClassFromString(类名),
              let 方法 = class_getInstanceMethod(类, NSSelectorFromString(方法名))
        else { return }
        method_setImplementation(方法, 实现)
    }
}
