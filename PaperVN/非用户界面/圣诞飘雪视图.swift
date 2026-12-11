import CoreGraphics
import Foundation
import QuartzCore
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - 预渲染高清冰晶雪花纹理（64×64 @2x，纯白主体配微冷冰蓝轮廓，浅色底/彩色卡片/深色底皆清晰通透）

private enum 圣诞雪花纹理 {
    static let 冰晶雪花: CGImage? = 渲染纹理(尺寸: 64) { ctx, size in
        let center = CGPoint(x: size / 2, y: size / 2)
        let armLength = size * 0.40

        func 构建雪花路径() -> CGPath {
            let path = CGMutablePath()
            for i in 0..<6 {
                let angle = CGFloat(i) * (.pi / 3)
                let dx = cos(angle)
                let dy = sin(angle)
                let tip = CGPoint(x: center.x + dx * armLength, y: center.y + dy * armLength)
                path.move(to: center)
                path.addLine(to: tip)

                for ratio in [CGFloat(0.46), CGFloat(0.72)] {
                    let origin = CGPoint(x: center.x + dx * armLength * ratio, y: center.y + dy * armLength * ratio)
                    let len = armLength * (ratio < 0.6 ? 0.30 : 0.22)
                    for sign in [CGFloat(-1), CGFloat(1)] {
                        let bAngle = angle + sign * (.pi / 3.4)
                        path.move(to: origin)
                        path.addLine(to: CGPoint(
                            x: origin.x + cos(bAngle) * len,
                            y: origin.y + sin(bAngle) * len
                        ))
                    }
                }
            }
            return path
        }

        let flakePath = 构建雪花路径()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        ctx.addPath(flakePath)
        ctx.setStrokeColor(CGColor(red: 0.36, green: 0.58, blue: 0.82, alpha: 0.68))
        ctx.setLineWidth(5.6)
        ctx.strokePath()

        ctx.addPath(flakePath)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.98))
        ctx.setLineWidth(2.6)
        ctx.strokePath()

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: center.x - 3.6, y: center.y - 3.6, width: 7.2, height: 7.2))
    }

    static let 柔雪片: CGImage? = 渲染纹理(尺寸: 32) { ctx, size in
        let center = CGPoint(x: size / 2, y: size / 2)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let colors = [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.98),
            CGColor(red: 0.86, green: 0.93, blue: 1.0, alpha: 0.72),
            CGColor(red: 0.50, green: 0.68, blue: 0.88, alpha: 0.28),
            CGColor(red: 0.50, green: 0.68, blue: 0.88, alpha: 0),
        ] as CFArray
        let locations: [CGFloat] = [0, 0.42, 0.76, 1]
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
            ctx.drawRadialGradient(
                gradient,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: size / 2,
                options: []
            )
        }
    }

    private static func 渲染纹理(尺寸 size: Int, draw: (CGContext, CGFloat) -> Void) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        draw(ctx, CGFloat(size))
        return ctx.makeImage()
    }
}

/// 构造左右均衡飘落的冰晶与柔雪片粒子（对称微风，绝不一边倒只往右飘）。
private func 构造飘雪粒子(深色: Bool, 向上为正: Bool) -> [CAEmitterCell] {
    let direction: CGFloat = 向上为正 ? -.pi / 2 : .pi / 2
    let gravityY: CGFloat = 向上为正 ? -5.0 : 5.0

    let crystalTint: CGColor = 深色
        ? CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.92)
        : CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.94)
    let softTint: CGColor = 深色
        ? CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.78)
        : CGColor(red: 0.90, green: 0.95, blue: 1.0, alpha: 0.85)

    var cells: [CAEmitterCell] = []

    if let crystalImage = 圣诞雪花纹理.冰晶雪花 {
        // 左右两组对称微风冰晶，飘落方向自然错落
        for drift in [CGFloat(-1.8), CGFloat(1.8)] {
            let crystal = CAEmitterCell()
            crystal.contents = crystalImage
            crystal.contentsScale = 2.0
            crystal.color = crystalTint
            crystal.birthRate = 1.6
            crystal.lifetime = 9.0
            crystal.lifetimeRange = 2.0
            crystal.velocity = 46
            crystal.velocityRange = 16
            crystal.emissionLongitude = direction
            crystal.emissionRange = .pi / 4.2
            crystal.yAcceleration = gravityY
            crystal.xAcceleration = drift
            crystal.scale = 0.60
            crystal.scaleRange = 0.22
            crystal.spin = drift > 0 ? 0.45 : -0.45
            crystal.spinRange = 0.65
            crystal.alphaRange = 0.12
            crystal.alphaSpeed = -0.088
            cells.append(crystal)
        }
    }

    if let dotImage = 圣诞雪花纹理.柔雪片 {
        let dot = CAEmitterCell()
        dot.contents = dotImage
        dot.contentsScale = 2.0
        dot.color = softTint
        dot.birthRate = 3.8
        dot.lifetime = 8.5
        dot.lifetimeRange = 2.2
        dot.velocity = 36
        dot.velocityRange = 14
        dot.emissionLongitude = direction
        dot.emissionRange = .pi / 4.0
        dot.yAcceleration = gravityY * 0.7
        dot.xAcceleration = 0
        dot.scale = 0.64
        dot.scaleRange = 0.28
        dot.alphaRange = 0.15
        dot.alphaSpeed = -0.095
        cells.append(dot)
    }

    return cells
}

/// 卡片积雪抖散时的碎雪粒（向上抛散再回落消融，平时 birthRate = 0 完全休眠）。
private func 构造卡片抖散粒子(深色: Bool, 向上为正: Bool) -> [CAEmitterCell] {
    let upDirection: CGFloat = 向上为正 ? .pi / 2 : -.pi / 2
    let gravityY: CGFloat = 向上为正 ? -160 : 160

    let crystalTint: CGColor = 深色
        ? CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.94)
        : CGColor(red: 0.92, green: 0.96, blue: 1.0, alpha: 0.92)
    let puffTint: CGColor = 深色
        ? CGColor(red: 0.95, green: 0.98, blue: 1.0, alpha: 0.82)
        : CGColor(red: 0.86, green: 0.93, blue: 1.0, alpha: 0.80)

    var cells: [CAEmitterCell] = []

    if let crystalImage = 圣诞雪花纹理.冰晶雪花 {
        let flake = CAEmitterCell()
        flake.contents = crystalImage
        flake.contentsScale = 2.0
        flake.color = crystalTint
        flake.birthRate = 48
        flake.lifetime = 0.85
        flake.lifetimeRange = 0.30
        flake.velocity = 82
        flake.velocityRange = 38
        flake.emissionLongitude = upDirection
        flake.emissionRange = .pi * 0.65
        flake.yAcceleration = gravityY
        flake.scale = 0.36
        flake.scaleRange = 0.16
        flake.spin = 1.4
        flake.spinRange = 2.2
        flake.alphaSpeed = -1.15
        cells.append(flake)
    }

    if let dotImage = 圣诞雪花纹理.柔雪片 {
        let puff = CAEmitterCell()
        puff.contents = dotImage
        puff.contentsScale = 2.0
        puff.color = puffTint
        puff.birthRate = 90
        puff.lifetime = 0.70
        puff.lifetimeRange = 0.25
        puff.velocity = 64
        puff.velocityRange = 34
        puff.emissionLongitude = upDirection
        puff.emissionRange = .pi * 0.75
        puff.yAcceleration = gravityY * 0.85
        puff.scale = 0.44
        puff.scaleRange = 0.22
        puff.alphaSpeed = -1.4
        cells.append(puff)
    }

    return cells
}

private func 积雪三层颜色(深色: Bool) -> (影边: CGColor, 雪体: CGColor, 雪心: CGColor) {
    if 深色 {
        return (
            影边: CGColor(red: 0.56, green: 0.74, blue: 0.94, alpha: 0.34),
            雪体: CGColor(red: 0.88, green: 0.94, blue: 1.0, alpha: 0.93),
            雪心: CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.98)
        )
    } else {
        return (
            影边: CGColor(red: 0.36, green: 0.52, blue: 0.72, alpha: 0.30),
            雪体: CGColor(red: 0.90, green: 0.95, blue: 1.0, alpha: 0.95),
            雪心: CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.99)
        )
    }
}

private func 更新积雪路径(_ layer: CAShapeLayer, 目标 path: CGPath, 动画时长 duration: CFTimeInterval) {
    if duration > 0.01, let fromPath = layer.presentation()?.path ?? layer.path {
        let anim = CABasicAnimation(keyPath: "path")
        anim.fromValue = fromPath
        anim.toValue = path
        anim.duration = duration
        anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(anim, forKey: "cardSnowPath")
    }
    layer.path = path
}

// MARK: - 顶部轻雪层（左右均衡飘落，不碰底部悬浮 Tab 栏）

#if os(iOS)
private struct iOS轻雪宿主视图: UIViewRepresentable {
    let 活跃: Bool
    let 深色: Bool

    func makeUIView(context: Context) -> iOS轻雪UIView {
        let view = iOS轻雪UIView()
        view.配置(活跃: 活跃, 深色: 深色)
        return view
    }

    func updateUIView(_ uiView: iOS轻雪UIView, context: Context) {
        uiView.配置(活跃: 活跃, 深色: 深色)
    }
}

private final class iOS轻雪UIView: UIView {
    override class var layerClass: AnyClass { CAEmitterLayer.self }
    private var emitterLayer: CAEmitterLayer { layer as! CAEmitterLayer }

    private var 上次深色: Bool?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        emitterLayer.emitterShape = .line
        emitterLayer.renderMode = .unordered
        emitterLayer.masksToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        emitterLayer.emitterPosition = CGPoint(x: bounds.midX, y: -10)
        emitterLayer.emitterSize = CGSize(width: max(bounds.width, 1), height: 1)
    }

    func 配置(活跃: Bool, 深色: Bool) {
        if 上次深色 != 深色 {
            上次深色 = 深色
            emitterLayer.emitterCells = 构造飘雪粒子(深色: 深色, 向上为正: false)
        }
        let targetRate: Float = 活跃 ? 1.0 : 0.0
        if emitterLayer.birthRate != targetRate {
            emitterLayer.birthRate = targetRate
        }
    }
}
#elseif os(macOS)
private struct Mac轻雪宿主视图: NSViewRepresentable {
    let 活跃: Bool
    let 深色: Bool

    func makeNSView(context: Context) -> Mac轻雪NSView {
        let view = Mac轻雪NSView()
        view.配置(活跃: 活跃, 深色: 深色)
        return view
    }

    func updateNSView(_ nsView: Mac轻雪NSView, context: Context) {
        nsView.配置(活跃: 活跃, 深色: 深色)
    }
}

private final class Mac轻雪NSView: NSView {
    private let emitterLayer = CAEmitterLayer()
    private var 上次深色: Bool?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        emitterLayer.emitterShape = .line
        emitterLayer.renderMode = .unordered
        emitterLayer.masksToBounds = true
        layer?.addSublayer(emitterLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emitterLayer.frame = bounds
        emitterLayer.emitterPosition = CGPoint(x: bounds.midX, y: bounds.height + 10)
        emitterLayer.emitterSize = CGSize(width: max(bounds.width, 1), height: 1)
        CATransaction.commit()
    }

    func 配置(活跃: Bool, 深色: Bool) {
        if 上次深色 != 深色 {
            上次深色 = 深色
            emitterLayer.emitterCells = 构造飘雪粒子(深色: 深色, 向上为正: true)
        }
        let targetRate: Float = 活跃 ? 1.0 : 0.0
        if emitterLayer.birthRate != targetRate {
            emitterLayer.birthRate = targetRate
        }
    }
}
#endif

/// 限制在页面上半区的轻盈纯 GPU 飘雪层：左右均衡飘落、不拦截点击、在碰到悬浮 Tab 栏前自然渐隐。
struct 圣诞顶部轻雪层: View {
    let 活跃: Bool
    var 高度: CGFloat = 420

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if !reduceMotion {
                #if os(iOS)
                iOS轻雪宿主视图(活跃: 活跃 && scenePhase == .active, 深色: colorScheme == .dark)
                #elseif os(macOS)
                Mac轻雪宿主视图(活跃: 活跃 && scenePhase == .active, 深色: colorScheme == .dark)
                #endif
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 高度)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Today 故事卡片顶沿真动态积雪层（随飘雪慢慢堆厚，滑动/摇一摇/扫过时抖落散开）

/// 挂在 Today 故事卡片顶沿的真实物理动态积雪层。
/// 仅裁切顶部两连续圆角（零离屏 mask），抖散碎雪可向上飞出卡片顶沿；完全不碰底部悬浮 Tab 栏与详情页。
struct 圣诞卡片动态积雪层: View {
    let 圆角: CGFloat
    var 相位种子: Int = 0

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if !reduceMotion {
                #if os(iOS)
                iOS卡片动态积雪宿主视图(
                    圆角: 圆角,
                    相位偏移: Int(UInt(bitPattern: 相位种子) % 44),
                    活跃: scenePhase == .active,
                    深色: colorScheme == .dark
                )
                #elseif os(macOS)
                Mac卡片动态积雪宿主视图(
                    圆角: 圆角,
                    相位偏移: Int(UInt(bitPattern: 相位种子) % 44),
                    活跃: scenePhase == .active,
                    深色: colorScheme == .dark
                )
                #endif
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: max(圆角 + 14, 34), alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// 圣诞主题生效时，为卡片顶沿接入真实动态积雪（随飘雪堆厚，滑动/摇晃抖落散开）。
    func 圣诞卡片动态积雪(圆角: CGFloat, 相位种子: Int = 0) -> some View {
        modifier(圣诞卡片动态积雪修饰器(圆角: 圆角, 相位种子: 相位种子))
    }
}

private struct 圣诞卡片动态积雪修饰器: ViewModifier {
    let 圆角: CGFloat
    let 相位种子: Int
    private var 节日主题 = 节日主题中心.shared

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if 节日主题.当前.是圣诞 {
                圣诞卡片动态积雪层(圆角: 圆角, 相位种子: 相位种子)
            }
        }
    }
}

#if os(iOS)
private struct iOS卡片动态积雪宿主视图: UIViewRepresentable {
    let 圆角: CGFloat
    let 相位偏移: Int
    let 活跃: Bool
    let 深色: Bool

    func makeUIView(context: Context) -> iOS卡片动态积雪UIView {
        let view = iOS卡片动态积雪UIView(圆角: 圆角, 相位偏移: 相位偏移)
        view.配置(圆角: 圆角, 活跃: 活跃, 深色: 深色)
        return view
    }

    func updateUIView(_ uiView: iOS卡片动态积雪UIView, context: Context) {
        uiView.配置(圆角: 圆角, 活跃: 活跃, 深色: 深色)
    }

    static func dismantleUIView(_ uiView: iOS卡片动态积雪UIView, coordinator: ()) {
        uiView.停止并注销()
    }
}

private final class iOS卡片动态积雪UIView: UIView, 卡片动态积雪接收者 {
    private var 圆角: CGFloat
    private let 相位偏移: Int

    /// 硬件圆角裁剪层：仅裁切顶部两连续圆角，绝不截断下沿雪坡
    private let 积雪裁切层 = CALayer()
    private let 影边层 = CAShapeLayer()
    private let 雪体层 = CAShapeLayer()
    private let 雪心层 = CAShapeLayer()
    /// 放在裁切层外，允许抖散碎雪粒向上飞出卡片顶沿
    private let 抖散发射层 = CAEmitterLayer()

    private var 最新高度场: 卡片雪堆高度场?
    private var 上次深色: Bool?
    private var 上次宽度: CGFloat = 0
    private var 活跃中 = false
    private var 脉冲关闭任务: DispatchWorkItem?

    init(圆角: CGFloat, 相位偏移: Int) {
        self.圆角 = 圆角
        self.相位偏移 = 相位偏移
        super.init(frame: .zero)

        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = false

        积雪裁切层.cornerRadius = 圆角
        积雪裁切层.cornerCurve = .continuous
        积雪裁切层.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        积雪裁切层.masksToBounds = true

        积雪裁切层.addSublayer(影边层)
        积雪裁切层.addSublayer(雪体层)
        积雪裁切层.addSublayer(雪心层)

        抖散发射层.emitterShape = .line
        抖散发射层.renderMode = .unordered
        抖散发射层.birthRate = 0

        layer.addSublayer(积雪裁切层)
        layer.addSublayer(抖散发射层)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            停止并注销()
        } else if 活跃中 {
            圣诞积雪中心.shared.注册(self)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        积雪裁切层.frame = bounds
        影边层.frame = bounds
        雪体层.frame = bounds
        雪心层.frame = bounds
        抖散发射层.frame = bounds
        抖散发射层.emitterPosition = CGPoint(x: bounds.midX, y: 4)
        抖散发射层.emitterSize = CGSize(width: max(bounds.width * 0.86, 1), height: 2)
        CATransaction.commit()

        if abs(bounds.width - 上次宽度) > 1 {
            上次宽度 = bounds.width
            if let field = 最新高度场 {
                刷新路径(field, 动画时长: 0)
            }
        }
    }

    func 配置(圆角 newRadius: CGFloat, 活跃: Bool, 深色: Bool) {
        if abs(圆角 - newRadius) > 0.5 {
            圆角 = newRadius
            积雪裁切层.cornerRadius = newRadius
            if let field = 最新高度场 {
                刷新路径(field, 动画时长: 0)
            }
        }
        if 上次深色 != 深色 {
            上次深色 = 深色
            let colors = 积雪三层颜色(深色: 深色)
            影边层.fillColor = colors.影边
            雪体层.fillColor = colors.雪体
            雪心层.fillColor = colors.雪心
            抖散发射层.emitterCells = 构造卡片抖散粒子(深色: 深色, 向上为正: false)
        }
        guard 活跃中 != 活跃 else { return }
        活跃中 = 活跃
        if 活跃, window != nil {
            圣诞积雪中心.shared.注册(self)
        } else if !活跃 {
            停止并注销()
        }
    }

    func 停止并注销() {
        脉冲关闭任务?.cancel()
        脉冲关闭任务 = nil
        抖散发射层.birthRate = 0
        圣诞积雪中心.shared.注销(self)
    }

    func 积雪已更新(_ 高度场: 卡片雪堆高度场, 动画时长: CFTimeInterval) {
        最新高度场 = 高度场
        刷新路径(高度场, 动画时长: 动画时长)
    }

    func 积雪抖散(强度: Float, 局部归一化X: CGFloat?) {
        guard bounds.width > 12 else { return }
        脉冲关闭任务?.cancel()
        let x = 局部归一化X.map { bounds.width * $0 } ?? bounds.midX
        let width = 局部归一化X != nil ? 42 : bounds.width * 0.86

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        抖散发射层.emitterPosition = CGPoint(x: x, y: 4)
        抖散发射层.emitterSize = CGSize(width: max(width, 12), height: 2)
        抖散发射层.birthRate = 强度
        CATransaction.commit()

        let stop = DispatchWorkItem { [weak self] in
            self?.抖散发射层.birthRate = 0
        }
        脉冲关闭任务 = stop
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11, execute: stop)
    }

    private func 刷新路径(_ field: 卡片雪堆高度场, 动画时长 duration: CFTimeInterval) {
        let w = bounds.width
        let h = bounds.height
        guard w > 8, h > 4 else { return }
        let shadow = field.生成顶沿路径(宽度: w, 容器高度: h, 圆角: 圆角, 基线偏移: 1.6, 相位偏移: 相位偏移, 向上为正: false)
        let body = field.生成顶沿路径(宽度: w, 容器高度: h, 圆角: 圆角, 基线偏移: 0, 相位偏移: 相位偏移, 向上为正: false)
        let crest = field.生成顶沿路径(宽度: w, 容器高度: h, 圆角: 圆角, 基线偏移: -2.0, 相位偏移: 相位偏移, 向上为正: false)
        更新积雪路径(影边层, 目标: shadow, 动画时长: duration)
        更新积雪路径(雪体层, 目标: body, 动画时长: duration)
        更新积雪路径(雪心层, 目标: crest, 动画时长: duration)
    }
}
#elseif os(macOS)
private struct Mac卡片动态积雪宿主视图: NSViewRepresentable {
    let 圆角: CGFloat
    let 相位偏移: Int
    let 活跃: Bool
    let 深色: Bool

    func makeNSView(context: Context) -> Mac卡片动态积雪NSView {
        let view = Mac卡片动态积雪NSView(圆角: 圆角, 相位偏移: 相位偏移)
        view.配置(圆角: 圆角, 活跃: 活跃, 深色: 深色)
        return view
    }

    func updateNSView(_ nsView: Mac卡片动态积雪NSView, context: Context) {
        nsView.配置(圆角: 圆角, 活跃: 活跃, 深色: 深色)
    }

    static func dismantleNSView(_ nsView: Mac卡片动态积雪NSView, coordinator: ()) {
        nsView.停止并注销()
    }
}

private final class Mac卡片动态积雪NSView: NSView, 卡片动态积雪接收者 {
    private var 圆角: CGFloat
    private let 相位偏移: Int

    private let 积雪裁切层 = CALayer()
    private let 影边层 = CAShapeLayer()
    private let 雪体层 = CAShapeLayer()
    private let 雪心层 = CAShapeLayer()
    private let 抖散发射层 = CAEmitterLayer()

    private var 最新高度场: 卡片雪堆高度场?
    private var 上次深色: Bool?
    private var 上次宽度: CGFloat = 0
    private var 活跃中 = false
    private var 脉冲关闭任务: DispatchWorkItem?
    private var 鼠标监听器: Any?
    private var 上次扫雪时刻: TimeInterval = 0

    init(圆角: CGFloat, 相位偏移: Int) {
        self.圆角 = 圆角
        self.相位偏移 = 相位偏移
        super.init(frame: .zero)

        wantsLayer = true
        layer?.masksToBounds = false

        积雪裁切层.cornerRadius = 圆角
        积雪裁切层.cornerCurve = .continuous
        // macOS Core Animation 默认坐标系 y 向上，顶部两圆角为 MaxY
        积雪裁切层.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        积雪裁切层.masksToBounds = true

        积雪裁切层.addSublayer(影边层)
        积雪裁切层.addSublayer(雪体层)
        积雪裁切层.addSublayer(雪心层)

        抖散发射层.emitterShape = .line
        抖散发射层.renderMode = .unordered
        抖散发射层.birthRate = 0

        layer?.addSublayer(积雪裁切层)
        layer?.addSublayer(抖散发射层)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            停止并注销()
        } else if 活跃中 {
            启动监听并注册()
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        积雪裁切层.frame = bounds
        影边层.frame = bounds
        雪体层.frame = bounds
        雪心层.frame = bounds
        抖散发射层.frame = bounds
        抖散发射层.emitterPosition = CGPoint(x: bounds.midX, y: max(bounds.height - 4, 0))
        抖散发射层.emitterSize = CGSize(width: max(bounds.width * 0.86, 1), height: 2)
        CATransaction.commit()

        if abs(bounds.width - 上次宽度) > 1 {
            上次宽度 = bounds.width
            if let field = 最新高度场 {
                刷新路径(field, 动画时长: 0)
            }
        }
    }

    func 配置(圆角 newRadius: CGFloat, 活跃: Bool, 深色: Bool) {
        if abs(圆角 - newRadius) > 0.5 {
            圆角 = newRadius
            积雪裁切层.cornerRadius = newRadius
            if let field = 最新高度场 {
                刷新路径(field, 动画时长: 0)
            }
        }
        if 上次深色 != 深色 {
            上次深色 = 深色
            let colors = 积雪三层颜色(深色: 深色)
            影边层.fillColor = colors.影边
            雪体层.fillColor = colors.雪体
            雪心层.fillColor = colors.雪心
            抖散发射层.emitterCells = 构造卡片抖散粒子(深色: 深色, 向上为正: true)
        }
        guard 活跃中 != 活跃 else { return }
        活跃中 = 活跃
        if 活跃, window != nil {
            启动监听并注册()
        } else if !活跃 {
            停止并注销()
        }
    }

    private func 启动监听并注册() {
        圣诞积雪中心.shared.注册(self)
        if 鼠标监听器 == nil {
            鼠标监听器 = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.处理光标移动(event)
                }
                return event
            }
        }
    }

    func 停止并注销() {
        脉冲关闭任务?.cancel()
        脉冲关闭任务 = nil
        抖散发射层.birthRate = 0
        if let monitor = 鼠标监听器 {
            NSEvent.removeMonitor(monitor)
            鼠标监听器 = nil
        }
        圣诞积雪中心.shared.注销(self)
    }

    func 积雪已更新(_ 高度场: 卡片雪堆高度场, 动画时长: CFTimeInterval) {
        最新高度场 = 高度场
        刷新路径(高度场, 动画时长: 动画时长)
    }

    func 积雪抖散(强度: Float, 局部归一化X: CGFloat?) {
        guard bounds.width > 12 else { return }
        脉冲关闭任务?.cancel()
        let x = 局部归一化X.map { bounds.width * $0 } ?? bounds.midX
        let width = 局部归一化X != nil ? 42 : bounds.width * 0.86

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        抖散发射层.emitterPosition = CGPoint(x: x, y: max(bounds.height - 4, 0))
        抖散发射层.emitterSize = CGSize(width: max(width, 12), height: 2)
        抖散发射层.birthRate = 强度
        CATransaction.commit()

        let stop = DispatchWorkItem { [weak self] in
            self?.抖散发射层.birthRate = 0
        }
        脉冲关闭任务 = stop
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11, execute: stop)
    }

    private func 处理光标移动(_ event: NSEvent) {
        guard 活跃中, let window, event.window === window, bounds.width > 20 else { return }
        let local = convert(event.locationInWindow, from: nil)
        guard local.x >= 0, local.x <= bounds.width,
              local.y >= bounds.height - 24, local.y <= bounds.height + 6 else { return }

        let now = ProcessInfo.processInfo.systemUptime
        guard now - 上次扫雪时刻 >= 0.08 else { return }
        上次扫雪时刻 = now

        let nx = local.x / bounds.width
        let intensity = 圣诞积雪中心.shared.响应局部扫雪(归一化横坐标: nx)
        if intensity > 0.04 {
            积雪抖散(强度: intensity, 局部归一化X: nx)
        }
    }

    private func 刷新路径(_ field: 卡片雪堆高度场, 动画时长 duration: CFTimeInterval) {
        let w = bounds.width
        let h = bounds.height
        guard w > 8, h > 4 else { return }
        let shadow = field.生成顶沿路径(宽度: w, 容器高度: h, 圆角: 圆角, 基线偏移: 1.6, 相位偏移: 相位偏移, 向上为正: true)
        let body = field.生成顶沿路径(宽度: w, 容器高度: h, 圆角: 圆角, 基线偏移: 0, 相位偏移: 相位偏移, 向上为正: true)
        let crest = field.生成顶沿路径(宽度: w, 容器高度: h, 圆角: 圆角, 基线偏移: -2.0, 相位偏移: 相位偏移, 向上为正: true)
        更新积雪路径(影边层, 目标: shadow, 动画时长: duration)
        更新积雪路径(雪体层, 目标: body, 动画时长: duration)
        更新积雪路径(雪心层, 目标: crest, 动画时长: duration)
    }
}
#endif
