import CoreGraphics
import Foundation
#if os(iOS)
import UIKit
#endif

/// 贴在卡片顶沿的一维物理雪堆高度场。
/// 随落雪在局部增高并通过安息角向两侧自然滑坡；滑动、晃动或光标扫过时塌落并触发碎雪飞散。
nonisolated struct 卡片雪堆高度场: Sendable, Equatable {
    let 列数: Int
    let 最大高度: CGFloat
    private(set) var 高度: [CGFloat]
    private var 随机状态: UInt64
    private let 最大坡差: CGFloat = 1.35

    init(列数: Int = 44, 最大高度: CGFloat = 12, 种子: UInt64 = 0x2026_1225) {
        self.列数 = max(8, 列数)
        self.最大高度 = max(4, 最大高度)
        self.高度 = Array(repeating: 0, count: self.列数)
        self.随机状态 = 种子 == 0 ? 1 : 种子
    }

    var 平均高度: CGFloat {
        guard !高度.isEmpty else { return 0 }
        return 高度.reduce(0, +) / CGFloat(高度.count)
    }

    var 最高高度: CGFloat {
        高度.max() ?? 0
    }

    /// 预热极薄的一层初始霜雪，随后肉眼可见地随落雪一点点堆厚。
    mutating func 预热初始薄雪(步数: Int = 5) {
        for _ in 0..<步数 {
            落雪一拍(粒数: 2, 增量倍率: 0.42)
        }
    }

    /// 模拟落雪局部堆积并通过安息角松弛向两侧平滑滑坡。
    @discardableResult
    mutating func 落雪一拍(粒数 count: Int = 3, 增量倍率 scale: CGFloat = 1.0) -> Bool {
        guard 平均高度 < 最大高度 * 0.82 else { return false }

        let kernel: [CGFloat] = [0.22, 0.62, 1.0, 0.62, 0.22]
        var changed = false

        for _ in 0..<count {
            let center = Int(下一个随机数() % UInt64(列数))
            let deposit = (0.28 + 0.30 * 下一个单位小数()) * scale
            for (offsetIndex, weight) in kernel.enumerated() {
                let idx = center + offsetIndex - 2
                guard idx >= 0, idx < 列数 else { continue }
                let next = min(最大高度, 高度[idx] + deposit * weight)
                if next > 高度[idx] + 0.001 {
                    高度[idx] = next
                    changed = true
                }
            }
        }

        if changed {
            执行安息角松弛(轮数: 2)
        }
        return changed
    }

    /// 滑动页面时按滚动速度削薄积雪并带轻微偏移。返回 0...1 抖散强度。
    @discardableResult
    mutating func 滑动抖落(速度 speed: CGFloat) -> CGFloat {
        guard 最高高度 > 0.4 else { return 0 }
        let normalized = min(1.0, max(0.0, (abs(speed) - 10) / 68))
        guard normalized > 0.02 else { return 0 }

        let before = 平均高度
        let retention = max(0.28, 1.0 - normalized * 0.56)
        let direction = speed >= 0 ? 1 : -1

        var next = 高度
        for i in 0..<列数 {
            let neighbor = min(列数 - 1, max(0, i + direction))
            let shifted = 高度[i] * 0.78 + 高度[neighbor] * 0.22
            let jitter = 0.88 + 0.22 * 下一个单位小数()
            let reduced = shifted * retention * jitter
            next[i] = reduced < 0.22 ? 0 : reduced
        }
        高度 = next
        执行安息角松弛(轮数: 1)

        let shed = max(0, before - 平均高度)
        return min(1.0, shed / max(最大高度 * 0.24, 1))
    }

    /// 摇一摇设备时大幅震散积雪，只留极薄残雪。返回 0...1 震散强度。
    @discardableResult
    mutating func 晃动震散() -> CGFloat {
        let before = 平均高度
        guard before > 0.35 else { return 0 }

        for i in 0..<列数 {
            let residual = 高度[i] * (0.06 + 0.10 * 下一个单位小数())
            高度[i] = residual < 0.25 ? 0 : residual
        }
        执行安息角松弛(轮数: 1)
        return min(1.0, before / max(最大高度 * 0.35, 1))
    }

    /// macOS 光标扫过卡片顶沿时局部拨开雪窝。
    @discardableResult
    mutating func 局部拨开(归一化横坐标 normalizedX: CGFloat, 半径列数 radius: Int = 3, 力度 strength: CGFloat = 0.55) -> CGFloat {
        guard 最高高度 > 0.5 else { return 0 }
        let center = min(列数 - 1, max(0, Int((normalizedX * CGFloat(列数 - 1)).rounded())))
        var displaced: CGFloat = 0

        for offset in -radius...radius {
            let idx = center + offset
            guard idx >= 0, idx < 列数 else { continue }
            let falloff = 1.0 - CGFloat(abs(offset)) / CGFloat(radius + 1)
            let cut = 高度[idx] * strength * falloff
            高度[idx] = max(0, 高度[idx] - cut)
            displaced += cut
        }

        let sidePush = displaced * 0.16
        let leftBank = center - radius - 1
        let rightBank = center + radius + 1
        if leftBank >= 0 { 高度[leftBank] = min(最大高度, 高度[leftBank] + sidePush) }
        if rightBank < 列数 { 高度[rightBank] = min(最大高度, 高度[rightBank] + sidePush) }

        if displaced > 0.04 {
            执行安息角松弛(轮数: 1)
        }
        return min(1.0, displaced / 7.5)
    }

    /// 生成贴合卡片顶沿向下垂落的平滑积雪路径。
    /// - `相位偏移` 让不同卡片从同一高度场截取不同起伏，自然不呆板；
    /// - `向上为正`: iOS 为 `false`（顶边在 y = 0，向下增大）；macOS 为 `true`（顶边在 y = containerHeight，向下减小）。
    func 生成顶沿路径(
        宽度 width: CGFloat,
        容器高度 containerHeight: CGFloat,
        圆角 cornerRadius: CGFloat,
        基线偏移 offset: CGFloat = 0,
        相位偏移 phaseShift: Int = 0,
        向上为正: Bool
    ) -> CGPath {
        let path = CGMutablePath()
        guard width > 8, containerHeight > 4, 最高高度 > 0.15 else { return path }

        let topY: CGFloat = 向上为正 ? containerHeight : 0
        let step = width / CGFloat(列数 - 1)
        let shoulderColumns = max(2, Int((min(cornerRadius * 0.7, width * 0.15) / max(step, 1)).rounded()))

        func 采样高度(_ i: Int) -> CGFloat {
            let wrapped = ((i + phaseShift) % 列数 + 列数) % 列数
            let raw = 高度[wrapped]
            guard raw > 0.18 else { return 0 }
            // 左右圆角肩部自然略厚顺滑收弧，贴合连续圆角不突兀
            let edgeDist = min(i, (列数 - 1) - i)
            let shoulderScale: CGFloat = edgeDist < shoulderColumns
                ? (0.72 + 0.28 * CGFloat(edgeDist) / CGFloat(max(shoulderColumns, 1)))
                : 1.0
            return max(0, raw * shoulderScale + offset)
        }

        func surfaceY(depth: CGFloat) -> CGFloat {
            向上为正 ? (containerHeight - depth) : depth
        }

        path.move(to: CGPoint(x: 0, y: topY))
        let firstY = surfaceY(depth: 采样高度(0))
        path.addLine(to: CGPoint(x: 0, y: firstY))

        for i in 1..<列数 {
            let prev = CGPoint(x: CGFloat(i - 1) * step, y: surfaceY(depth: 采样高度(i - 1)))
            let curr = CGPoint(x: CGFloat(i) * step, y: surfaceY(depth: 采样高度(i)))
            let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
            path.addQuadCurve(to: mid, control: prev)
        }
        path.addLine(to: CGPoint(x: width, y: surfaceY(depth: 采样高度(列数 - 1))))
        path.addLine(to: CGPoint(x: width, y: topY))
        path.closeSubpath()
        return path
    }

    private mutating func 执行安息角松弛(轮数 rounds: Int) {
        guard 列数 >= 2 else { return }
        for _ in 0..<rounds {
            for i in 0..<(列数 - 1) {
                let diff = 高度[i] - 高度[i + 1]
                if abs(diff) > 最大坡差 {
                    let transfer = (abs(diff) - 最大坡差) * 0.42
                    if diff > 0 {
                        高度[i] -= transfer
                        高度[i + 1] = min(最大高度, 高度[i + 1] + transfer)
                    } else {
                        高度[i + 1] -= transfer
                        高度[i] = min(最大高度, 高度[i] + transfer)
                    }
                }
            }
        }
    }

    private mutating func 下一个随机数() -> UInt64 {
        随机状态 ^= 随机状态 >> 12
        随机状态 ^= 随机状态 << 25
        随机状态 ^= 随机状态 >> 27
        return 随机状态 &* 2_685_821_657_736_338_717
    }

    private mutating func 下一个单位小数() -> CGFloat {
        CGFloat(下一个随机数() & 0xFFFF) / CGFloat(0xFFFF)
    }
}

/// 卡片动态积雪观察者协议：原生 `UIView`/`NSView` 直接接收更新，完全绕开 SwiftUI 视图重绘。
@MainActor
protocol 卡片动态积雪接收者: AnyObject {
    func 积雪已更新(_ 高度场: 卡片雪堆高度场, 动画时长: CFTimeInterval)
    func 积雪抖散(强度: Float, 局部归一化X: CGFloat?)
}

/// 全局唯一的卡片动态积雪中心（非 `@Observable`，绝不触发 SwiftUI 页面重绘）。
/// 所有可见故事卡片共用同一个 0.4s 低频定时器，iOS 晃动直接复用 `紧急回避中心` 现有的单一 `CMMotionManager`（主队列回调）。
@MainActor
final class 圣诞积雪中心 {
    static let shared = 圣诞积雪中心()

    private(set) var 高度场: 卡片雪堆高度场
    private final class 弱引用盒 {
        weak var value: (any 卡片动态积雪接收者)?
        init(_ value: any 卡片动态积雪接收者) { self.value = value }
    }

    private var 接收者列表: [弱引用盒] = []
    private var 落雪定时器: Timer?
    private var 上次滚动格: Int?
    private var 上次滚动时刻: TimeInterval = 0
    private var 上次抖落时刻: TimeInterval = 0

    #if os(iOS)
    private var 上次晃动时刻: TimeInterval = 0
    private lazy var 触觉反馈 = UIImpactFeedbackGenerator(style: .soft)
    #endif

    private init() {
        var initial = 卡片雪堆高度场(列数: 44, 最大高度: 12)
        initial.预热初始薄雪(步数: 5)
        self.高度场 = initial
    }

    func 注册(_ receiver: any 卡片动态积雪接收者) {
        清理已释放接收者()
        if !接收者列表.contains(where: { $0.value === receiver }) {
            接收者列表.append(弱引用盒(receiver))
        }
        receiver.积雪已更新(高度场, 动画时长: 0)
        更新运行状态()
    }

    func 注销(_ receiver: any 卡片动态积雪接收者) {
        接收者列表.removeAll { $0.value == nil || $0.value === receiver }
        更新运行状态()
    }

    /// 供 `Today页面` / `MacToday页面` 的 `onScrollGeometryChange` 调用（已量化为安全 `Int` 格，绝无 NaN 风险）。
    func 响应滚动格(_ bucket: Int) {
        defer { 上次滚动格 = bucket }
        guard let previous = 上次滚动格 else { return }
        let delta = CGFloat((bucket - previous) * 8)
        guard abs(delta) >= 16 else { return }

        let now = ProcessInfo.processInfo.systemUptime
        上次滚动时刻 = now
        guard now - 上次抖落时刻 >= 0.14 else { return }
        上次抖落时刻 = now

        let intensity = 高度场.滑动抖落(速度: delta)
        guard intensity > 0.04 else { return }
        广播更新(动画时长: 0.22)
        广播抖散(强度: Float(min(1.0, 0.35 + intensity * 0.65)), 局部归一化X: nil)
    }

    func 重置滚动基线() {
        上次滚动格 = nil
    }

    /// 响应 macOS 光标扫过某张卡片顶沿。
    func 响应局部扫雪(归一化横坐标 nx: CGFloat) -> Float {
        let displaced = 高度场.局部拨开(归一化横坐标: nx, 半径列数: 3, 力度: 0.52)
        guard displaced > 0.04 else { return 0 }
        广播更新(动画时长: 0.16)
        return Float(min(0.95, 0.30 + displaced * 0.65))
    }

    func 触发晃动震散() {
        上次滚动时刻 = ProcessInfo.processInfo.systemUptime
        let intensity = 高度场.晃动震散()
        guard intensity > 0.05 else { return }
        #if os(iOS)
        触觉反馈.impactOccurred(intensity: min(1.0, max(0.45, intensity)))
        #endif
        广播更新(动画时长: 0.24)
        广播抖散(强度: Float(min(1.4, 0.75 + intensity * 0.65)), 局部归一化X: nil)
    }

    private func 清理已释放接收者() {
        接收者列表.removeAll { $0.value == nil }
    }

    private func 更新运行状态() {
        清理已释放接收者()
        if 接收者列表.isEmpty {
            停止定时器与传感器()
        } else {
            启动定时器与传感器()
        }
    }

    private func 启动定时器与传感器() {
        if 落雪定时器 == nil {
            let timer = Timer(timeInterval: 0.40, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.落雪定时更新()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            落雪定时器 = timer
        }
    }

    private func 停止定时器与传感器() {
        落雪定时器?.invalidate()
        落雪定时器 = nil
    }

    #if os(iOS)
    /// 由 `紧急回避中心` 现有的单一 `CMMotionManager`（在 `OperationQueue.main` 回调）转发设备加速度，
    /// 避免重复创建 `CMMotionManager` 冲突，并杜绝后台线程触发 Swift 6 MainActor 隔离断言。
    func 处理设备加速度(x: Double, y: Double, z: Double) {
        guard !接收者列表.isEmpty else { return }
        let magSquared = x * x + y * y + z * z
        guard magSquared > 1.35 * 1.35 else { return }
        尝试处理晃动()
    }

    private func 尝试处理晃动() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - 上次晃动时刻 > 0.75 else { return }
        上次晃动时刻 = now
        触发晃动震散()
    }
    #endif

    private func 落雪定时更新() {
        清理已释放接收者()
        guard !接收者列表.isEmpty else {
            停止定时器与传感器()
            return
        }
        // 刚刚滚动时跳过堆雪，保证滚动期间绝对零额外开销
        guard ProcessInfo.processInfo.systemUptime - 上次滚动时刻 > 0.45 else { return }
        if 高度场.落雪一拍(粒数: 3, 增量倍率: 0.95) {
            广播更新(动画时长: 0.36)
        }
    }

    private func 广播更新(动画时长 duration: CFTimeInterval) {
        清理已释放接收者()
        for box in 接收者列表 {
            box.value?.积雪已更新(高度场, 动画时长: duration)
        }
    }

    private func 广播抖散(强度 intensity: Float, 局部归一化X x: CGFloat?) {
        清理已释放接收者()
        for box in 接收者列表 {
            box.value?.积雪抖散(强度: intensity, 局部归一化X: x)
        }
    }
}
