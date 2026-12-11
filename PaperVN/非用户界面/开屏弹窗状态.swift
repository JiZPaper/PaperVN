import SwiftUI

/// 旧版本每次启动都会准备 Connect 的区域设置。必须在本次启动写入这些默认值前区分新装与升级。
enum 首次使用 {
    static let 已完成键 = "PaperVN.onboarding.completed"

    static func 准备(defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: 已完成键) == nil else { return }
        let 已经使用 = defaults.bool(forKey: PaperVNConnect自动策略.首次区域默认已应用键)
            || defaults.bool(forKey: 延迟免费说明.已读键)
            || defaults.string(forKey: 新功能介绍.已读修订号键) != nil
            || defaults.object(forKey: App设置键.contentFilterEnabled) != nil
        defaults.set(已经使用, forKey: 已完成键)
    }
}

enum 开屏介绍: Hashable, Identifiable {
    case 首次设置
    #if os(iOS)
    case 延迟免费, 新功能
    #endif

    var id: Self { self }

    static func 下一项(defaults: UserDefaults = .standard) -> Self? {
        let process = ProcessInfo.processInfo
        guard process.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return nil }
        if defaults.object(forKey: 首次使用.已完成键) as? Bool == false,
           !process.arguments.contains("-PaperVNSkipOnboarding") {
            return .首次设置
        }
        #if os(iOS)
        if 延迟免费说明.应显示(defaults: defaults) { return .延迟免费 }
        if 新功能介绍.应显示(defaults: defaults) { return .新功能 }
        #endif
        return nil
    }

    func 完成(defaults: UserDefaults = .standard) {
        switch self {
        case .首次设置:
            #if os(iOS)
            // 当前版本就是新用户的起点，从下一次功能更新起显示版本介绍。
            新功能介绍.标记已读(defaults: defaults)
            #endif
            defaults.set(true, forKey: 首次使用.已完成键)
        #if os(iOS)
        case .延迟免费: 延迟免费说明.标记已读(defaults: defaults)
        case .新功能: 新功能介绍.标记已读(defaults: defaults)
        #endif
        }
    }
}

/// 开屏页面由一个主窗口依次呈现。Today 简报和资料库提示等窗口关闭后再弹出。
@MainActor
@Observable
final class 开屏弹窗状态 {
    static let shared = 开屏弹窗状态()
    var 项目 = 开屏介绍.下一项()
    var 呈现窗口: UUID?
    var 进行中: Bool { 项目 != nil }
    var 简报显示中 = false
    /// 这次是从 Spotlight 打开作品进来的。每日简报不再自动弹出，否则会盖住作品详情。
    var 正在打开作品 = false
}

/// 启动时说明PaperVN改为“延迟免费”模式：一封信，看完一次后不再显示。
/// 还没看过这封信时先弹出它，关闭后再弹出新功能介绍。
enum 延迟免费说明 {
    static let 已读键 = "PaperVN.delayedFreeNotice.seen"

    static func 应显示(defaults: UserDefaults) -> Bool {
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1",
              !ProcessInfo.processInfo.arguments.contains("-PaperVNSkipDelayedFreeNotice") else {
            return false
        }
        return !defaults.bool(forKey: 已读键)
    }

    static func 标记已读(defaults: UserDefaults) {
        defaults.set(true, forKey: 已读键)
    }

    /// 落款日期
    static let 落款日期 = DateComponents(
        calendar: Calendar(identifier: .gregorian),
        timeZone: TimeZone(identifier: "Asia/Shanghai"),
        year: 2026, month: 10, day: 25, hour: 20
    ).date ?? .now
}

/// 启动时向用户介绍新功能：一页一个功能，每页附带可以直接上手的演示。
/// 修订号变了才会再显示；只写新增和重新设计的功能，不写问题修复。
enum 新功能介绍 {
    static let 修订号 = "2026.11"
    static let 已读修订号键 = "PaperVN.whatsNew.seenRevision"

    static func 应显示(defaults: UserDefaults) -> Bool {
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1",
              !ProcessInfo.processInfo.arguments.contains("-PaperVNSkipWhatsNew") else {
            return false
        }
        return defaults.string(forKey: 已读修订号键) != 修订号
    }

    static func 标记已读(defaults: UserDefaults) {
        defaults.set(修订号, forKey: 已读修订号键)
    }
}
