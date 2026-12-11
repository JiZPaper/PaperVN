#if DEBUG
import ObjectiveC
import QuartzCore
import UIKit
import os

// iOS / iPadOS 27 液态玻璃与滚动边缘视觉恢复（对齐 iOS 26 / macOS 26 风格）：
//
// 1. 液态玻璃对角打光：原位 Hook `CASDFKeyFillHighlightEffect` 的 `setKeyAngle:` / `setFillAngle:`，
//    将 OS 27 默认的上下打光（0° / 180°）旋转为 OS 26 的左上 / 右下对角打光（-45° / +135°），
//    并保留倾斜角偏移而不触发复制导致的外圈白晕。
// 2. 禁止液态玻璃背景降采样：Hook `CABackdropLayer` 的 `setFilters:` / `setScale:` /
//    `setReducesCaptureBitDepth:`，仅针对液态玻璃层（含 `glassBackground` / `glassForeground`
//    滤镜或关联 `CASDFLayer`）锁定 `scale = 1.0` 原生分辨率并禁止降色深。
// 3. 顶部渐进式模糊：在界面创建前为当前进程注册 `MPV8 = false` 默认值，配合全站柔和滚动边缘。
// 4. 液态玻璃 Sheet 去「玻璃叠玻璃」：仅当 Sheet 自身底板为液态玻璃时，抑制其上方嵌套的
//    `UIGlassEffect` 与导航栏按钮玻璃底板；普通非玻璃 Sheet 保持原有液态玻璃控件可用。
// 5. App 内 `IconRendering` 图标对角打光：若进程已加载 `ICRGlobalConfiguration` / `ICRIconLayer`，
//    将默认 0° 上下打光同步旋转为 -45° 对角打光。
// 6. iPadOS 27 悬浮侧边栏描边净化：配合 `悬浮Sidebar.swift`，清除侧边栏 `glassBackground`
//    左右暗边偏色与方向性打光，并绘制 360° 均匀 1pt 连续圆角细高光描边。
//
// 所有私有类与选择器均按运行时动态查找，并校验方法参数类型编码；符号不存在或编码不匹配时静默跳过。

nonisolated enum 液态玻璃26外观 {
    // MARK: - 开关配置（支持通过启动参数或 UserDefaults 单独开关与微调）

    private static let 禁用键 = "LiquidGlass26Disabled"
    private static let 对角打光键 = "LiquidGlass26DiagonalLight"
    private static let 图标对角打光键 = "LiquidGlass26DiagonalIconLight"
    private static let 打光角度键 = "LiquidGlass26LightAngle"
    private static let 禁止降采样键 = "LiquidGlass26NoDownsampling"
    private static let 顶部渐进模糊键 = "LiquidGlass26ProgressiveBlur"
    private static let 玻璃Sheet去嵌套键 = "LiquidGlass26NoGlassOnGlassSheet"
    private static let 侧边栏均匀描边键 = "LiquidGlass26SidebarRim"

    private static nonisolated(unsafe) var 已应用 = false

    // MARK: - 关联对象键

    private static nonisolated(unsafe) var 玻璃背景层标记键: UInt8 = 0
    private static nonisolated(unsafe) var 侧边栏玻璃层标记键: UInt8 = 0
    private static nonisolated(unsafe) var 侧边栏高光层键: UInt8 = 0
    private static nonisolated(unsafe) var 已抑制嵌套玻璃键: UInt8 = 0

    // MARK: - 缓存的原始 IMP

    private static nonisolated(unsafe) var 原SDF设置主光角: IMP?
    private static nonisolated(unsafe) var 原SDF设置补光角: IMP?
    private static nonisolated(unsafe) var 原SDF层设置效果: IMP?

    private static nonisolated(unsafe) var 原背景层设置滤镜: IMP?
    private static nonisolated(unsafe) var 原背景层设置倍率: IMP?
    private static nonisolated(unsafe) var 原背景层设置降色深: IMP?
    private static nonisolated(unsafe) var 背景层倍率使用Float = false

    private static nonisolated(unsafe) var 原ICR配置Init: IMP?
    private static nonisolated(unsafe) var 原ICR配置设置光角: IMP?
    private static nonisolated(unsafe) var 原ICR配置设置光角组: IMP?
    private static nonisolated(unsafe) var 原ICR层Init: IMP?
    private static nonisolated(unsafe) var 原ICR层InitWithIcon: IMP?
    private static nonisolated(unsafe) var 原ICR层InitWithFinalized: IMP?
    private static nonisolated(unsafe) var 原ICR层设置光角: IMP?
    private static nonisolated(unsafe) var 原ICR层设置光角组: IMP?

    private static let logger = Logger(subsystem: "PaperVN", category: "液态玻璃26外观")
    private static nonisolated(unsafe) var 已记录光角次数 = 0
    private static nonisolated(unsafe) var 已记录倍率次数 = 0

    // MARK: - 公开入口

    @MainActor
    static func 应用() {
        guard #available(iOS 27.0, *), !已应用 else { return }
        已应用 = true

        guard !布尔偏好(禁用键, 默认值: false) else { return }

        if 布尔偏好(顶部渐进模糊键, 默认值: true) {
            UserDefaults.standard.register(defaults: ["MPV8": false])
        }

        if 布尔偏好(对角打光键, 默认值: true) {
            安装对角玻璃打光钩子()
        }

        if 布尔偏好(禁止降采样键, 默认值: true) || 布尔偏好(侧边栏均匀描边键, 默认值: true) {
            安装背景层钩子()
        }

        if 布尔偏好(图标对角打光键, 默认值: true) {
            安装图标打光钩子()
        }

        if 布尔偏好(玻璃Sheet去嵌套键, 默认值: true) {
            安装玻璃Sheet去嵌套钩子()
        }

        if UIDevice.current.userInterfaceIdiom == .pad,
           布尔偏好(侧边栏均匀描边键, 默认值: true) {
            安装侧边栏均匀描边钩子()
        }

        logger.info("已启用 iOS 27 液态玻璃 26 风格外观恢复（角度=\(打光角度度(), format: .fixed(precision: 1))°）")
    }

    // MARK: - 偏好读取与角度计算

    private static func 布尔偏好(_ 键: String, 默认值: Bool) -> Bool {
        guard let 对象 = UserDefaults.standard.object(forKey: 键) else { return 默认值 }
        if let 值 = 对象 as? Bool { return 值 }
        if let 数 = 对象 as? NSNumber { return 数.boolValue }
        return 默认值
    }

    private static func 打光角度度() -> Double {
        guard let 对象 = UserDefaults.standard.object(forKey: 打光角度键) else { return -45.0 }
        if let 数 = 对象 as? NSNumber { return 数.doubleValue }
        return -45.0
    }

    private static func 打光角度弧度() -> Double {
        打光角度度() * .pi / 180.0
    }

    private static func 归一化弧度(_ 角度: Double) -> Double {
        var r = 角度.truncatingRemainder(dividingBy: 2.0 * .pi)
        if r > .pi { r -= 2.0 * .pi }
        if r < -.pi { r += 2.0 * .pi }
        return r
    }

    private static func 旋转主光角(_ 原始角: Double) -> Double {
        // OS 27 默认正上打光在 0 rad 附近（支持轻微设备倾角偏移），旋转至 -45°（左上）
        if abs(原始角) < 0.55 {
            return 归一化弧度(原始角 + 打光角度弧度())
        }
        return 原始角
    }

    private static func 旋转补光角(_ 原始角: Double) -> Double {
        // OS 27 默认正下补光在 ±π rad 附近，同步旋转至 +135°（右下）
        if abs(归一化弧度(原始角 - .pi)) < 0.55 {
            return 归一化弧度(原始角 + 打光角度弧度())
        }
        return 原始角
    }

    // MARK: - 1. 液态玻璃对角打光（CASDFKeyFillHighlightEffect）

    private static func 安装对角玻璃打光钩子() {
        guard let 效果类 = NSClassFromString("CASDFKeyFillHighlightEffect") else { return }

        let 主光选择器 = NSSelectorFromString("setKeyAngle:")
        if let 方法 = class_getInstanceMethod(效果类, 主光选择器),
           let 编码 = 参数类型编码(方法: 方法, 索引: 2) {
            if 编码 == "d" {
                typealias 函数 = @convention(c) (AnyObject, Selector, Double) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                let 新实现: @convention(block) (AnyObject, Double) -> Void = { 自身, 角度 in
                    let 目标 = 旋转主光角(角度)
                    if 已记录光角次数 < 8 {
                        已记录光角次数 += 1
                        logger.debug("CASDF setKeyAngle: 原始=\(角度, format: .fixed(precision: 3)) -> 目标=\(目标, format: .fixed(precision: 3))")
                    }
                    原实现(自身, 主光选择器, 目标)
                }
                原SDF设置主光角 = 交换方法(类: 效果类, 选择器: 主光选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            } else if 编码 == "f" {
                typealias 函数 = @convention(c) (AnyObject, Selector, Float) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                let 新实现: @convention(block) (AnyObject, Float) -> Void = { 自身, 角度 in
                    let 目标 = Float(旋转主光角(Double(角度)))
                    原实现(自身, 主光选择器, 目标)
                }
                原SDF设置主光角 = 交换方法(类: 效果类, 选择器: 主光选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            }
        }

        let 补光选择器 = NSSelectorFromString("setFillAngle:")
        if let 方法 = class_getInstanceMethod(效果类, 补光选择器),
           let 编码 = 参数类型编码(方法: 方法, 索引: 2) {
            if 编码 == "d" {
                typealias 函数 = @convention(c) (AnyObject, Selector, Double) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                let 新实现: @convention(block) (AnyObject, Double) -> Void = { 自身, 角度 in
                    let 目标 = 旋转补光角(角度)
                    if 已记录光角次数 < 8 {
                        已记录光角次数 += 1
                        logger.debug("CASDF setFillAngle: 原始=\(角度, format: .fixed(precision: 3)) -> 目标=\(目标, format: .fixed(precision: 3))")
                    }
                    原实现(自身, 补光选择器, 目标)
                }
                原SDF设置补光角 = 交换方法(类: 效果类, 选择器: 补光选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            } else if 编码 == "f" {
                typealias 函数 = @convention(c) (AnyObject, Selector, Float) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                let 新实现: @convention(block) (AnyObject, Float) -> Void = { 自身, 角度 in
                    let 目标 = Float(旋转补光角(Double(角度)))
                    原实现(自身, 补光选择器, 目标)
                }
                原SDF设置补光角 = 交换方法(类: 效果类, 选择器: 补光选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            }
        }
    }

    // MARK: - 2. 禁止液态玻璃降采样 + 侧边栏去暗边（CABackdropLayer）

    private static func 滤镜数组包含液态玻璃(_ 滤镜数组: [Any]?) -> Bool {
        guard let 滤镜数组, !滤镜数组.isEmpty else { return false }
        let 类型选择器 = NSSelectorFromString("type")
        let 名称选择器 = NSSelectorFromString("name")
        typealias 取字符串 = @convention(c) (AnyObject, Selector) -> AnyObject?

        for 项 in 滤镜数组 {
            let 对象 = 项 as AnyObject
            if 对象.responds(to: 类型选择器),
               let 方法 = class_getInstanceMethod(object_getClass(对象), 类型选择器) {
                let 函数 = unsafeBitCast(method_getImplementation(方法), to: 取字符串.self)
                if let 类型名 = 函数(对象, 类型选择器) as? String,
                   类型名 == "glassBackground" || 类型名 == "glassForeground" {
                    return true
                }
            }
            if 对象.responds(to: 名称选择器),
               let 方法 = class_getInstanceMethod(object_getClass(对象), 名称选择器) {
                let 函数 = unsafeBitCast(method_getImplementation(方法), to: 取字符串.self)
                if let 名称 = 函数(对象, 名称选择器) as? String,
                   名称 == "glassBackground" || 名称 == "glassForeground" {
                    return true
                }
            }
        }
        return false
    }

    private static func 是液态玻璃背景层(_ 层: CALayer) -> Bool {
        if objc_getAssociatedObject(层, &玻璃背景层标记键) != nil {
            return true
        }
        var 命中 = 滤镜数组包含液态玻璃(层.filters)
        if !命中, let sdf类 = NSClassFromString("CASDFLayer") {
            if let 子层数组 = 层.sublayers {
                for 子层 in 子层数组 where 子层.isKind(of: sdf类) {
                    命中 = true
                    break
                }
            }
            if !命中 {
                var 父层 = 层.superlayer
                for _ in 0..<3 {
                    guard let 当前 = 父层 else { break }
                    if 当前.isKind(of: sdf类) {
                        命中 = true
                        break
                    }
                    父层 = 当前.superlayer
                }
            }
        }
        if 命中 {
            objc_setAssociatedObject(层, &玻璃背景层标记键, true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        return 命中
    }

    private static func 强制满分辨率玻璃背景层(_ 层: CALayer) {
        guard 布尔偏好(禁止降采样键, 默认值: true) else { return }

        let 取倍率选择器 = NSSelectorFromString("scale")
        let 设倍率选择器 = NSSelectorFromString("setScale:")
        if let 原设倍率 = 原背景层设置倍率, 层.responds(to: 取倍率选择器),
           let 取方法 = class_getInstanceMethod(object_getClass(层), 取倍率选择器) {
            if 背景层倍率使用Float {
                typealias 取函数 = @convention(c) (AnyObject, Selector) -> Float
                typealias 设函数 = @convention(c) (AnyObject, Selector, Float) -> Void
                let 当前 = unsafeBitCast(method_getImplementation(取方法), to: 取函数.self)(层, 取倍率选择器)
                if 当前 > 0, 当前 < 1.0 {
                    unsafeBitCast(原设倍率, to: 设函数.self)(层, 设倍率选择器, 1.0)
                }
            } else {
                typealias 取函数 = @convention(c) (AnyObject, Selector) -> Double
                typealias 设函数 = @convention(c) (AnyObject, Selector, Double) -> Void
                let 当前 = unsafeBitCast(method_getImplementation(取方法), to: 取函数.self)(层, 取倍率选择器)
                if 当前 > 0, 当前 < 1.0 {
                    unsafeBitCast(原设倍率, to: 设函数.self)(层, 设倍率选择器, 1.0)
                }
            }
        }

        let 取降色深选择器 = NSSelectorFromString("reducesCaptureBitDepth")
        let 设降色深选择器 = NSSelectorFromString("setReducesCaptureBitDepth:")
        if let 原设降色深 = 原背景层设置降色深, 层.responds(to: 取降色深选择器),
           let 取方法 = class_getInstanceMethod(object_getClass(层), 取降色深选择器) {
            typealias 取函数 = @convention(c) (AnyObject, Selector) -> Bool
            typealias 设函数 = @convention(c) (AnyObject, Selector, Bool) -> Void
            let 当前 = unsafeBitCast(method_getImplementation(取方法), to: 取函数.self)(层, 取降色深选择器)
            if 当前 {
                unsafeBitCast(原设降色深, to: 设函数.self)(层, 设降色深选择器, false)
            }
        }
    }

    private static func 层位于已标记侧边栏玻璃内(_ 层: CALayer) -> Bool {
        var 当前: CALayer? = 层
        for _ in 0..<14 {
            guard let c = 当前 else { break }
            if objc_getAssociatedObject(c, &侧边栏玻璃层标记键) != nil {
                return true
            }
            当前 = c.superlayer
        }
        return false
    }

    private static func 清除侧边栏玻璃暗边偏色(_ 层: CALayer) {
        guard let 滤镜数组 = 层.filters, !滤镜数组.isEmpty else { return }
        let 类型选择器 = NSSelectorFromString("type")
        typealias 取字符串 = @convention(c) (AnyObject, Selector) -> AnyObject?
        for 项 in 滤镜数组 {
            let 对象 = 项 as AnyObject
            guard 对象.responds(to: 类型选择器),
                  let 方法 = class_getInstanceMethod(object_getClass(对象), 类型选择器),
                  let 类型名 = unsafeBitCast(method_getImplementation(方法), to: 取字符串.self)(对象, 类型选择器) as? String,
                  类型名 == "glassBackground"
            else { continue }

            let 强度键路径 = "filters.glassBackground.inputKeyFillHighlightAmount"
            if let 强度 = 层.value(forKeyPath: 强度键路径) as? NSNumber, abs(强度.doubleValue) > 0.001 {
                层.setValue(0.0, forKeyPath: 强度键路径)
            }
            let 偏色键路径 = "filters.glassBackground.inputKeyFillHighlightColorBias"
            if let 偏色 = 层.value(forKeyPath: 偏色键路径) as? NSNumber, abs(偏色.doubleValue) > 0.001 {
                层.setValue(0.0, forKeyPath: 偏色键路径)
            }
            break
        }
    }

    private static func 安装背景层钩子() {
        guard let 背景层类 = NSClassFromString("CABackdropLayer") else { return }
        let 禁降采样 = 布尔偏好(禁止降采样键, 默认值: true)
        let 侧边栏净化 = 布尔偏好(侧边栏均匀描边键, 默认值: true)

        if 禁降采样 {
            let 设倍率选择器 = NSSelectorFromString("setScale:")
            if let 方法 = class_getInstanceMethod(背景层类, 设倍率选择器),
               let 编码 = 参数类型编码(方法: 方法, 索引: 2) {
                if 编码 == "d" {
                    背景层倍率使用Float = false
                    typealias 函数 = @convention(c) (AnyObject, Selector, Double) -> Void
                    let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                    let 新实现: @convention(block) (AnyObject, Double) -> Void = { 自身, 倍率 in
                        var 最终 = 倍率
                        if 倍率 > 0, 倍率 < 1.0, let 层 = 自身 as? CALayer, 是液态玻璃背景层(层) {
                            最终 = 1.0
                            if 已记录倍率次数 < 6 {
                                已记录倍率次数 += 1
                                logger.debug("CABackdropLayer setScale: 原始=\(倍率, format: .fixed(precision: 3)) -> 锁定 1.0")
                            }
                        }
                        原实现(自身, 设倍率选择器, 最终)
                    }
                    原背景层设置倍率 = 交换方法(类: 背景层类, 选择器: 设倍率选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
                } else if 编码 == "f" {
                    背景层倍率使用Float = true
                    typealias 函数 = @convention(c) (AnyObject, Selector, Float) -> Void
                    let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                    let 新实现: @convention(block) (AnyObject, Float) -> Void = { 自身, 倍率 in
                        var 最终 = 倍率
                        if 倍率 > 0, 倍率 < 1.0, let 层 = 自身 as? CALayer, 是液态玻璃背景层(层) {
                            最终 = 1.0
                        }
                        原实现(自身, 设倍率选择器, 最终)
                    }
                    原背景层设置倍率 = 交换方法(类: 背景层类, 选择器: 设倍率选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
                }
            }

            let 设降色深选择器 = NSSelectorFromString("setReducesCaptureBitDepth:")
            if let 方法 = class_getInstanceMethod(背景层类, 设降色深选择器) {
                typealias 函数 = @convention(c) (AnyObject, Selector, Bool) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                let 新实现: @convention(block) (AnyObject, Bool) -> Void = { 自身, 降色深 in
                    var 最终 = 降色深
                    if 降色深, let 层 = 自身 as? CALayer, 是液态玻璃背景层(层) {
                        最终 = false
                    }
                    原实现(自身, 设降色深选择器, 最终)
                }
                原背景层设置降色深 = 交换方法(类: 背景层类, 选择器: 设降色深选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            }
        }

        let 设滤镜选择器 = #selector(setter: CALayer.filters)
        if let 方法 = class_getInstanceMethod(背景层类, 设滤镜选择器) {
            typealias 函数 = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
            let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
            let 新实现: @convention(block) (AnyObject, AnyObject?) -> Void = { 自身, 滤镜对象 in
                原实现(自身, 设滤镜选择器, 滤镜对象)
                guard let 滤镜数组 = 滤镜对象 as? [Any], !滤镜数组.isEmpty,
                      let 层 = 自身 as? CALayer
                else { return }

                if 禁降采样, 滤镜数组包含液态玻璃(滤镜数组) || 是液态玻璃背景层(层) {
                    objc_setAssociatedObject(层, &玻璃背景层标记键, true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
                    强制满分辨率玻璃背景层(层)
                }
                if 侧边栏净化, 层位于已标记侧边栏玻璃内(层) {
                    清除侧边栏玻璃暗边偏色(层)
                }
            }
            原背景层设置滤镜 = 交换方法(类: 背景层类, 选择器: 设滤镜选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
        }
    }

    // MARK: - 3. App 内 IconRendering 对角打光（ICRGlobalConfiguration / ICRIconLayer）

    /// `{?=dd}` 在 64 位 arm64 上的寄存器 ABI 与 `CGPoint`（`struct { double x; double y; }`）完全一致。
    private static func 参数是双Double结构体(方法: Method, 索引: UInt32) -> Bool {
        guard let cStr = method_copyArgumentType(方法, 索引) else { return false }
        defer { free(cStr) }
        let 编码 = String(cString: cStr)
        return 编码.hasPrefix("{") && 编码.hasSuffix("dd}")
    }

    private static func 安装图标打光钩子() {
        if let 配置类 = NSClassFromString("ICRGlobalConfiguration") {
            let 设角选择器 = NSSelectorFromString("setLightAngle:")
            if let 方法 = class_getInstanceMethod(配置类, 设角选择器),
               参数类型编码(方法: 方法, 索引: 2) == "d" {
                typealias 函数 = @convention(c) (AnyObject, Selector, Double) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                let 新实现: @convention(block) (AnyObject, Double) -> Void = { 自身, 角 in
                    let 目标 = abs(角) < 0.05 ? 打光角度弧度() : 角
                    原实现(自身, 设角选择器, 目标)
                }
                原ICR配置设置光角 = 交换方法(类: 配置类, 选择器: 设角选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            }

            let 设角组选择器 = NSSelectorFromString("setLightAngles:")
            if let 方法 = class_getInstanceMethod(配置类, 设角组选择器),
               参数是双Double结构体(方法: 方法, 索引: 2) {
                typealias 函数 = @convention(c) (AnyObject, Selector, CGPoint) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                let 新实现: @convention(block) (AnyObject, CGPoint) -> Void = { 自身, 角组 in
                    var 输出 = 角组
                    if abs(输出.y) < 0.05 { 输出.y = 打光角度弧度() }
                    原实现(自身, 设角组选择器, 输出)
                }
                原ICR配置设置光角组 = 交换方法(类: 配置类, 选择器: 设角组选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            }

            let init选择器 = NSSelectorFromString("init")
            if let 方法 = class_getInstanceMethod(配置类, init选择器), let 原设角 = 原ICR配置设置光角 {
                typealias Init函数 = @convention(c) (Unmanaged<AnyObject>, Selector) -> Unmanaged<AnyObject>?
                typealias 设角函数 = @convention(c) (AnyObject, Selector, Double) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: Init函数.self)
                let 设角 = unsafeBitCast(原设角, to: 设角函数.self)
                let 新实现: @convention(block) (Unmanaged<AnyObject>) -> Unmanaged<AnyObject>? = { 自身 in
                    let 结果 = 原实现(自身, init选择器)
                    if let 结果 {
                        设角(结果.takeUnretainedValue(), 设角选择器, 打光角度弧度())
                    }
                    return 结果
                }
                原ICR配置Init = 交换方法(类: 配置类, 选择器: init选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            }
        }

        if let 图标层类 = NSClassFromString("ICRIconLayer") {
            let 设角选择器 = NSSelectorFromString("setLightAngle:")
            if let 方法 = class_getInstanceMethod(图标层类, 设角选择器),
               参数类型编码(方法: 方法, 索引: 2) == "d" {
                typealias 函数 = @convention(c) (AnyObject, Selector, Double) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                let 新实现: @convention(block) (AnyObject, Double) -> Void = { 自身, 角 in
                    let 目标 = abs(角) < 0.05 ? 打光角度弧度() : 角
                    原实现(自身, 设角选择器, 目标)
                }
                原ICR层设置光角 = 交换方法(类: 图标层类, 选择器: 设角选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            }

            let 设角组选择器 = NSSelectorFromString("setLightAngles:")
            if let 方法 = class_getInstanceMethod(图标层类, 设角组选择器),
               参数是双Double结构体(方法: 方法, 索引: 2) {
                typealias 函数 = @convention(c) (AnyObject, Selector, CGPoint) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                let 新实现: @convention(block) (AnyObject, CGPoint) -> Void = { 自身, 角组 in
                    var 输出 = 角组
                    if abs(输出.y) < 0.05 { 输出.y = 打光角度弧度() }
                    原实现(自身, 设角组选择器, 输出)
                }
                原ICR层设置光角组 = 交换方法(类: 图标层类, 选择器: 设角组选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            }

            if let 原设角 = 原ICR层设置光角 {
                typealias 设角函数 = @convention(c) (AnyObject, Selector, Double) -> Void
                let 设角 = unsafeBitCast(原设角, to: 设角函数.self)

                let init选择器 = NSSelectorFromString("init")
                if let 方法 = class_getInstanceMethod(图标层类, init选择器) {
                    typealias Init函数 = @convention(c) (Unmanaged<AnyObject>, Selector) -> Unmanaged<AnyObject>?
                    let 原实现 = unsafeBitCast(method_getImplementation(方法), to: Init函数.self)
                    let 新实现: @convention(block) (Unmanaged<AnyObject>) -> Unmanaged<AnyObject>? = { 自身 in
                        let 结果 = 原实现(自身, init选择器)
                        if let 结果 { 设角(结果.takeUnretainedValue(), 设角选择器, 打光角度弧度()) }
                        return 结果
                    }
                    原ICR层Init = 交换方法(类: 图标层类, 选择器: init选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
                }

                for (名称, 存储指针) in [
                    ("initWithIcon:", { (imp: IMP?) in 原ICR层InitWithIcon = imp }),
                    ("initWithFinalizedIcon:", { (imp: IMP?) in 原ICR层InitWithFinalized = imp }),
                ] {
                    let 选择器 = NSSelectorFromString(名称)
                    if let 方法 = class_getInstanceMethod(图标层类, 选择器) {
                        typealias Init函数 = @convention(c) (Unmanaged<AnyObject>, Selector, AnyObject?) -> Unmanaged<AnyObject>?
                        let 原实现 = unsafeBitCast(method_getImplementation(方法), to: Init函数.self)
                        let 新实现: @convention(block) (Unmanaged<AnyObject>, AnyObject?) -> Unmanaged<AnyObject>? = { 自身, 参数 in
                            let 结果 = 原实现(自身, 选择器, 参数)
                            if let 结果 { 设角(结果.takeUnretainedValue(), 设角选择器, 打光角度弧度()) }
                            return 结果
                        }
                        存储指针(交换方法(类: 图标层类, 选择器: 选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现)))
                    }
                }
            }
        }
    }

    // MARK: - 4. 液态玻璃 Sheet 去嵌套（仅当 Sheet 自身为液态玻璃时生效）

    @MainActor
    private static func 所属Sheet容器(_ 视图: UIView) -> UIView? {
        var 当前: UIView? = 视图
        while let v = 当前 {
            let 类名 = NSStringFromClass(type(of: v))
            if 类名.contains("UIDropShadowView") || 类名.contains("Sheet") && v.superview.map({ NSStringFromClass(type(of: $0)).contains("UITransitionView") }) == true {
                return v
            }
            if let vc = v.next as? UIViewController,
               vc.presentationController is UISheetPresentationController,
               vc.view === v {
                return v.superview ?? v
            }
            当前 = v.superview
        }
        return nil
    }

    @MainActor
    private static func 视图铺满容器(_ 视图: UIView, 容器: UIView) -> Bool {
        let 容器尺寸 = 容器.bounds.size
        guard 容器尺寸.width > 40, 容器尺寸.height > 40 else { return false }
        let 转换矩形 = 视图.convert(视图.bounds, to: 容器)
        return 转换矩形.width >= 容器尺寸.width * 0.80 && 转换矩形.height >= 容器尺寸.height * 0.80
    }

    @MainActor
    private static func 查找Sheet自身液态玻璃底板(_ 容器: UIView) -> UIView? {
        var 队列: [(UIView, Int)] = [(容器, 0)]
        var 索引 = 0
        while 索引 < 队列.count && 索引 < 48 {
            let (当前, 深度) = 队列[索引]
            索引 += 1
            if let ev = 当前 as? UIVisualEffectView,
               ev.effect is UIGlassEffect,
               视图铺满容器(ev, 容器: 容器) {
                return ev
            }
            if 深度 <= 3,
               视图铺满容器(当前, 容器: 容器),
               是液态玻璃背景层(当前.layer) {
                return 当前
            }
            if 深度 < 4 {
                for 子视图 in 当前.subviews {
                    队列.append((子视图, 深度 + 1))
                }
            }
        }
        return nil
    }

    @MainActor
    private static func 抑制嵌套液态玻璃视图(_ 效果视图: UIVisualEffectView) {
        guard 效果视图.window != nil,
              效果视图.effect is UIGlassEffect,
              let sheet容器 = 所属Sheet容器(效果视图),
              let sheet自身玻璃 = 查找Sheet自身液态玻璃底板(sheet容器)
        else { return }

        // 绝不移除 Sheet 自身底板或铺满 Sheet 的主背景玻璃
        if 效果视图 === sheet自身玻璃 || 视图铺满容器(效果视图, 容器: sheet容器) {
            return
        }
        guard objc_getAssociatedObject(效果视图, &已抑制嵌套玻璃键) == nil else { return }
        objc_setAssociatedObject(效果视图, &已抑制嵌套玻璃键, true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        效果视图.effect = nil
    }

    @MainActor
    private static func 隐藏液态玻璃Sheet导航栏按钮底板(_ 导航栏: UINavigationBar) {
        guard 导航栏.window != nil,
              let sheet容器 = 所属Sheet容器(导航栏),
              查找Sheet自身液态玻璃底板(sheet容器) != nil,
              let 项 = 导航栏.topItem
        else { return }

        for 按钮 in (项.leftBarButtonItems ?? []) + (项.rightBarButtonItems ?? [])
        where !按钮.hidesSharedBackground {
            按钮.hidesSharedBackground = true
        }
    }

    @MainActor
    private static func 安装玻璃Sheet去嵌套钩子() {
        在UIView方法后(类: UIVisualEffectView.self, 方法名: "didMoveToWindow") { 视图 in
            if let ev = 视图 as? UIVisualEffectView {
                抑制嵌套液态玻璃视图(ev)
            }
        }
        在UIView方法后(类: UIVisualEffectView.self, 方法名: "layoutSubviews") { 视图 in
            if let ev = 视图 as? UIVisualEffectView {
                抑制嵌套液态玻璃视图(ev)
            }
        }
        在UIView方法后(类: UINavigationBar.self, 方法名: "layoutSubviews") { 视图 in
            if let bar = 视图 as? UINavigationBar {
                隐藏液态玻璃Sheet导航栏按钮底板(bar)
            }
        }
    }

    // MARK: - 5. iPadOS 27 悬浮侧边栏去暗边 + 360° 均匀细高光描边

    @MainActor
    private static func 安装侧边栏均匀描边钩子() {
        if let sdf层类 = NSClassFromString("CASDFLayer") {
            let 设效果选择器 = NSSelectorFromString("setEffect:")
            if let 方法 = class_getInstanceMethod(sdf层类, 设效果选择器) {
                typealias 函数 = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
                let 原实现 = unsafeBitCast(method_getImplementation(方法), to: 函数.self)
                let keyFill类: AnyClass? = NSClassFromString("CASDFKeyFillHighlightEffect")
                let 新实现: @convention(block) (AnyObject, AnyObject?) -> Void = { 自身, 效果 in
                    原实现(自身, 设效果选择器, 效果)
                    guard let 效果, let keyFill类, 效果.isKind(of: keyFill类),
                          let 层 = 自身 as? CALayer,
                          层位于已标记侧边栏玻璃内(层)
                    else { return }
                    层.isHidden = true
                    层.opacity = 0
                }
                原SDF层设置效果 = 交换方法(类: sdf层类, 选择器: 设效果选择器, 方法: 方法, 新实现: imp_implementationWithBlock(新实现))
            }
        }

        guard let 侧栏类 = NSClassFromString("_UITabOutlineView") else { return }
        在UIView方法后(类: 侧栏类, 方法名: "layoutSubviews") { 视图 in
            刷新悬浮侧边栏描边(视图)
        }
    }

    @MainActor
    private static func 刷新悬浮侧边栏描边(_ 侧栏视图: UIView) {
        // 仅在悬浮样式（圆角生效且四边内缩）下应用均匀高光描边
        guard 侧栏视图.bounds.width > 40,
              侧栏视图.bounds.height > 40,
              侧栏视图.frame.minX >= 4 || 侧栏视图.frame.minY >= 4 || 侧栏视图.layer.cornerRadius > 0
        else { return }

        objc_setAssociatedObject(侧栏视图.layer, &侧边栏玻璃层标记键, true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        抑制侧边栏方向光(侧栏视图.layer, 剩余深度: 3)

        let 描边层: CALayer
        if let 已有 = objc_getAssociatedObject(侧栏视图, &侧边栏高光层键) as? CALayer {
            描边层 = 已有
            if 描边层.superlayer !== 侧栏视图.layer {
                侧栏视图.layer.addSublayer(描边层)
            }
        } else {
            let 新层 = CALayer()
            新层.zPosition = 50
            新层.cornerCurve = .continuous
            新层.borderWidth = 1.0
            新层.backgroundColor = nil
            侧栏视图.layer.addSublayer(新层)
            objc_setAssociatedObject(侧栏视图, &侧边栏高光层键, 新层, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            描边层 = 新层
        }

        let 深色 = 侧栏视图.traitCollection.userInterfaceStyle == .dark
        let 颜色 = 深色
            ? UIColor(white: 1.0, alpha: 0.16).cgColor
            : UIColor(white: 1.0, alpha: 0.85).cgColor
        let 圆角 = 侧栏视图.layer.cornerRadius > 0 ? 侧栏视图.layer.cornerRadius : 悬浮Sidebar.圆角最小半径

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        描边层.frame = 侧栏视图.bounds
        描边层.cornerRadius = 圆角
        描边层.borderColor = 颜色
        CATransaction.commit()
    }

    private static func 抑制侧边栏方向光(_ 层: CALayer, 剩余深度: Int = 6) {
        if let sdf类 = NSClassFromString("CASDFLayer"), 层.isKind(of: sdf类) {
            let 取效果选择器 = NSSelectorFromString("effect")
            if 层.responds(to: 取效果选择器),
               let 方法 = class_getInstanceMethod(object_getClass(层), 取效果选择器) {
                typealias 取对象 = @convention(c) (AnyObject, Selector) -> AnyObject?
                let 效果 = unsafeBitCast(method_getImplementation(方法), to: 取对象.self)(层, 取效果选择器)
                if let 效果,
                   let keyFill类 = NSClassFromString("CASDFKeyFillHighlightEffect"),
                   效果.isKind(of: keyFill类) {
                    if !层.isHidden || 层.opacity > 0 {
                        层.isHidden = true
                        层.opacity = 0
                    }
                }
            }
        }
        清除侧边栏玻璃暗边偏色(层)
        guard 剩余深度 > 0, let 子层数组 = 层.sublayers else { return }
        for 子层 in 子层数组 {
            抑制侧边栏方向光(子层, 剩余深度: 剩余深度 - 1)
        }
    }

    // MARK: - 底层方法交换辅助

    private static func 参数类型编码(方法: Method, 索引: UInt32) -> Character? {
        guard let cStr = method_copyArgumentType(方法, 索引) else { return nil }
        defer { free(cStr) }
        return String(cString: cStr).first
    }

    @discardableResult
    private static func 交换方法(
        类: AnyClass,
        选择器: Selector,
        方法: Method,
        新实现: IMP
    ) -> IMP {
        let 原实现 = method_getImplementation(方法)
        if class_addMethod(类, 选择器, 新实现, method_getTypeEncoding(方法)) {
            return 原实现
        }
        return method_setImplementation(方法, 新实现)
    }

    private static func 在UIView方法后(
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
        _ = 交换方法(类: 类, 选择器: 选择器, 方法: 方法, 新实现: 新实现)
    }
}
#endif
