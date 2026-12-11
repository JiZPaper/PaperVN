import Combine
import OSLog
import StoreKit
import SwiftUI

/// PaperVN Senkou 订阅：动画、漫画、轻小说相关功能采用“延迟免费”，2030年12月1日前逐步开放为免费。
/// 已购买 PaperVN Premium 的用户终身解锁（Premium 已停止销售）。
@MainActor
final class PaperVNSenkou中心: ObservableObject {
    static let shared = PaperVNSenkou中心()

    static let productID = "PaperVN_Senkou"

    private static let logger = Logger(subsystem: "com.jizpaper.PaperVN", category: "Senkou")

    @Published private(set) var 已解锁 = false
    /// 读取完购买记录之前不知道是否已解锁：同步要等它，界面先不显示付费页面。
    @Published private(set) var 已确认 = false
    /// 通过 PaperVN Premium 终身解锁（不是订阅）。
    @Published private(set) var 由Premium解锁 = false
    /// PaperVN Premium 已停止销售，只有已购买的用户能看到它的页面。
    @Published private(set) var 已购买Premium = false

    static let 隐藏设置键 = "hidesDelayedFreeFeatures"

    /// 用户选择了“隐藏所有延迟免费功能”。
    @Published var 已选择隐藏 = UserDefaults.standard.bool(forKey: 隐藏设置键) {
        didSet { UserDefaults.standard.set(已选择隐藏, forKey: Self.隐藏设置键) }
    }

    /// Today 不显示动画、漫画、轻小说，搜索不显示它们，资料库不能切换到它们。
    var 隐藏延迟免费功能: Bool { 已选择隐藏 && !已解锁 }

    #if DEBUG
    /// 只在 Xcode 运行的 Debug 版本里：不改真实购买记录，直接把解锁状态当作某一种，方便反复测试。
    enum 调试状态类型: String, CaseIterable, Identifiable {
        case 跟随AppStore = "", 已订阅 = "subscribed", 已购买Premium = "premium", 未订阅 = "locked"
        var id: Self { self }
    }

    private static let 调试状态键 = "SenkouDebugOverride"

    @Published var 调试状态: 调试状态类型 = {
        // 兼容启动参数 -SenkouUnlocked YES
        if UserDefaults.standard.bool(forKey: "SenkouUnlocked") { return .已订阅 }
        return 调试状态类型(rawValue: UserDefaults.standard.string(forKey: 调试状态键) ?? "") ?? .跟随AppStore
    }() {
        didSet {
            UserDefaults.standard.set(调试状态.rawValue, forKey: Self.调试状态键)
            Task { await 刷新() }
        }
    }
    #endif

    private var 更新任务: Task<Void, Never>?
    private var 确认等待: [CheckedContinuation<Void, Never>] = []
    /// 应用内正在调用 StoreKit 购买/恢复期间暂停外部交易更新自动触发刷新，
    /// 避免系统支付弹窗尚未收起时就切换已解锁状态、提前卸载缩放弹窗。
    private var 应用内购买计数 = 0
    private var 有待处理的外部更新 = false

    var 正在应用内购买: Bool { 应用内购买计数 > 0 }

    func 开始应用内购买() {
        应用内购买计数 += 1
    }

    func 结束应用内购买(立即刷新外部更新: Bool = true) {
        应用内购买计数 = max(0, 应用内购买计数 - 1)
        guard 应用内购买计数 == 0, 有待处理的外部更新 else { return }
        有待处理的外部更新 = false
        if 立即刷新外部更新 {
            Task { await 刷新() }
        }
    }

    private func 处理外部交易更新() async {
        if 应用内购买计数 > 0 {
            有待处理的外部更新 = true
            return
        }
        await 刷新()
    }

    private init() {
        if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" {
            已解锁 = true
            已确认 = true
            return
        }
        更新任务 = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard case .verified(let transaction) = result,
                      transaction.productID == Self.productID else { continue }
                await transaction.finish()
                await self?.处理外部交易更新()
            }
        }
        Task { await 刷新() }
    }

    /// 等到购买记录读取完毕，返回是否已解锁。
    func 确认解锁() async -> Bool {
        if !已确认 {
            await withCheckedContinuation { 确认等待.append($0) }
        }
        return 已解锁
    }

    func 刷新() async {
        guard 更新任务 != nil else { return }
        var subscribed = false
        var premium = false
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.revocationDate == nil else { continue }
            switch transaction.productID {
            case Self.productID:
                if transaction.expirationDate.map({ $0 > .now }) ?? true { subscribed = true }
            case PaperVNPremiumStore.productID:
                // Premium 已停止销售，买过的都是之前的用户
                premium = true
            default:
                break
            }
        }
        #if DEBUG
        switch 调试状态 {
        case .跟随AppStore: break
        case .已订阅: (subscribed, premium) = (true, false)
        case .已购买Premium: (subscribed, premium) = (false, true)
        case .未订阅: (subscribed, premium) = (false, false)
        }
        #endif
        let wasUnlocked = 已解锁
        let wasConfirmed = 已确认
        已解锁 = subscribed || premium
        由Premium解锁 = premium && !subscribed
        已购买Premium = premium
        已确认 = true
        确认等待.forEach { $0.resume() }
        确认等待.removeAll()
        if 已解锁, !wasUnlocked, wasConfirmed {
            Self.logger.info("PaperVN Senkou unlocked")
            // 刚解锁时同步一次动画、漫画、轻小说资料库
            Task { await PaperVNSync中心.shared.同步动画漫画() }
        }
    }
}
