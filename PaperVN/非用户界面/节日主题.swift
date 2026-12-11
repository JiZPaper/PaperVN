import Combine
import Foundation
import Observation
import SwiftUI

/// 圣诞节时间窗口内的细分阶段。
nonisolated enum 圣诞阶段: String, Equatable, Sendable {
    /// 12月15日 – 12月23日、12月26日 – 12月27日
    case 圣诞季
    /// 12月24日
    case 平安夜
    /// 12月25日
    case 圣诞节
}

/// 当前生效的节日主题。
nonisolated enum 节日主题类型: Equatable, Sendable {
    case 无
    case 圣诞(阶段: 圣诞阶段)

    var 是圣诞: Bool {
        if case .圣诞 = self { return true }
        return false
    }

    var 圣诞阶段: 圣诞阶段? {
        if case let .圣诞(阶段) = self { return 阶段 }
        return nil
    }
}

/// 圣诞配色：克制的冬青绯红强调色、冷杉松绿与霜雪白，针对浅色、深色以及“增强对比度”分别调优。
nonisolated struct 暖金冬夜配色: Sendable {
    let colorScheme: ColorScheme
    let contrast: ColorSchemeContrast

    private var 是深色: Bool { colorScheme == .dark }
    private var 是高对比度: Bool { contrast == .increased }

    /// 全局强调色（冬青绯红）：用于 Tab/侧栏选中态、主要按钮、链接与 Today 眉标。
    var 主强调色: Color {
        switch (是深色, 是高对比度) {
        case (false, false):
            Color(.displayP3, red: 0.769, green: 0.204, blue: 0.239)
        case (false, true):
            Color(.displayP3, red: 0.620, green: 0.125, blue: 0.165)
        case (true, false):
            Color(.displayP3, red: 0.918, green: 0.353, blue: 0.384)
        case (true, true):
            Color(.displayP3, red: 0.980, green: 0.490, blue: 0.514)
        }
    }

    /// 冷杉松绿
    var 松针绿: Color {
        switch (是深色, 是高对比度) {
        case (false, false):
            Color(.displayP3, red: 0.118, green: 0.424, blue: 0.310)
        case (false, true):
            Color(.displayP3, red: 0.078, green: 0.325, blue: 0.235)
        case (true, false):
            Color(.displayP3, red: 0.267, green: 0.667, blue: 0.510)
        case (true, true):
            Color(.displayP3, red: 0.380, green: 0.788, blue: 0.624)
        }
    }

    /// 详情页液态玻璃的圣诞节色调（兼顾节日质感与封面文字对比度）。
    /// - `.clear` 有取样明暗补偿时：保持原补偿所需的深浅明度（暗底配白字用深冬绯红暗玻，亮底配黑字用清透冬雪亮玻）；
    /// - `.clear` 无取样补偿与 `.standard`（“色调”外观）：注入克制清透的圣诞冬红玻璃色调。
    func 详情液态玻璃色调(
        appearance: 沉浸详情外观,
        sample: 沉浸玻璃文字取样结果?,
        fallbackTint: Color?
    ) -> Color? {
        guard appearance != .reduced else { return nil }

        let contrastBoost: Double = 是高对比度 ? 0.05 : 0.0

        if appearance == .clear {
            if let sampled = sample?.glassTint {
                switch sampled.明暗 {
                case .black:
                    return Color(
                        red: 0.24,
                        green: 0.05,
                        blue: 0.08,
                        opacity: min(0.88, max(sampled.不透明度, 0.24) + contrastBoost)
                    )
                case .white:
                    return Color(
                        red: 0.99,
                        green: 0.93,
                        blue: 0.92,
                        opacity: min(0.92, max(sampled.不透明度, 0.24) + contrastBoost)
                    )
                }
            }

            if let sample {
                if sample.usesDarkText {
                    return Color(
                        red: 0.98,
                        green: 0.89,
                        blue: 0.88,
                        opacity: 0.18 + contrastBoost
                    )
                } else {
                    return Color(
                        red: 0.38,
                        green: 0.08,
                        blue: 0.12,
                        opacity: 0.22 + contrastBoost
                    )
                }
            }

            if fallbackTint != nil {
                return 是深色
                    ? Color(red: 0.42, green: 0.09, blue: 0.13, opacity: 0.22 + contrastBoost)
                    : Color(red: 0.86, green: 0.32, blue: 0.34, opacity: 0.12 + contrastBoost)
            }

            return 是深色
                ? Color(red: 0.50, green: 0.11, blue: 0.16, opacity: 0.18 + contrastBoost)
                : Color(red: 0.84, green: 0.28, blue: 0.31, opacity: 0.11 + contrastBoost)
        }

        // `.standard`（“色调”外观）
        return 是深色
            ? Color(red: 0.52, green: 0.12, blue: 0.17, opacity: 0.20 + contrastBoost)
            : Color(red: 0.84, green: 0.26, blue: 0.30, opacity: 0.12 + contrastBoost)
    }

    /// 制作人员、会社等全屏液态玻璃背景的克制圣诞色调。
    func 详情全屏玻璃背景色调(
        appearance: 沉浸详情外观,
        hasImage: Bool,
        fallbackTint: Color?
    ) -> Color? {
        guard appearance != .reduced else { return nil }
        if appearance == .clear && !hasImage && fallbackTint != nil {
            return 是深色
                ? Color(red: 0.40, green: 0.09, blue: 0.13, opacity: 0.20)
                : Color(red: 0.86, green: 0.32, blue: 0.34, opacity: 0.10)
        }
        return 是深色
            ? Color(red: 0.42, green: 0.10, blue: 0.14, opacity: 0.14)
            : Color(red: 0.86, green: 0.30, blue: 0.33, opacity: 0.09)
    }
}

/// 节日主题状态中心：Release 构建于每年 12月15日 – 12月27日 自动生效，无需额外设置项；
/// DEBUG 构建默认始终生效圣诞主题，并仍支持 `-ChristmasThemeSample`（`season`/`eve`/`day`/`off`/`YYYY-MM-DD`）覆盖。
@MainActor
@Observable
final class 节日主题中心 {
    static let shared = 节日主题中心()

    /// 圣诞主题自动生效区间（含起止日期）。
    nonisolated static let 圣诞起始日 = 15
    nonisolated static let 圣诞结束日 = 27
    nonisolated static let 调试参数键 = "ChristmasThemeSample"

    nonisolated static var 默认日历: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    private(set) var 当前: 节日主题类型

    private init() {
        self.当前 = Self.当前判定()
    }

    /// 刷新当前生效状态（回到前台、跨午夜时调用）。
    func 刷新(日期 date: Date = Date(), 日历 calendar: Calendar = 默认日历) {
        let 最新 = Self.当前判定(日期: date, 日历: calendar)
        if 最新 != 当前 {
            当前 = 最新
        }
    }

    /// 读取 DEBUG 启动参数（若有）并结合当前日期判定生效主题。
    /// DEBUG 构建未指定覆盖参数时默认生效圣诞主题（12月24日/25日保留平安夜/圣诞节阶段）。
    nonisolated static func 当前判定(
        日期 date: Date = Date(),
        日历 calendar: Calendar = 默认日历
    ) -> 节日主题类型 {
        if let 调试覆盖 = 读取调试覆盖() {
            return 判定(日期: date, 日历: calendar, 调试覆盖: 调试覆盖)
        }
        let 结果 = 判定(日期: date, 日历: calendar, 调试覆盖: nil)
        #if DEBUG
        return 结果.是圣诞 ? 结果 : .圣诞(阶段: .圣诞季)
        #else
        return 结果
        #endif
    }

    /// 供 `Today问候` 查询当前生效的圣诞阶段（兼容 DEBUG 预览覆盖）。
    nonisolated static func 有效圣诞阶段(
        日期 date: Date = Date(),
        日历 calendar: Calendar = 默认日历
    ) -> 圣诞阶段? {
        当前判定(日期: date, 日历: calendar).圣诞阶段
    }

    /// 纯函数判定：根据日期与可选的调试覆盖值返回对应的节日主题类型。
    nonisolated static func 判定(
        日期 date: Date = Date(),
        日历 calendar: Calendar = 默认日历,
        调试覆盖 debugOverride: String? = nil
    ) -> 节日主题类型 {
        if let raw = debugOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            if let 覆盖结果 = 解析调试覆盖(raw, 日历: calendar) {
                return 覆盖结果
            }
        }

        let components = calendar.dateComponents([.month, .day], from: date)
        guard components.month == 12,
              let day = components.day,
              (圣诞起始日...圣诞结束日).contains(day) else {
            return .无
        }

        switch day {
        case 24:
            return .圣诞(阶段: .平安夜)
        case 25:
            return .圣诞(阶段: .圣诞节)
        default:
            return .圣诞(阶段: .圣诞季)
        }
    }

    /// 解析调试覆盖字符串：支持 `season`/`1`/`true`/`yes`、`eve`/`24`、`day`/`25`、`off`/`0`/`false`/`none` 或 `YYYY-MM-DD`。
    nonisolated static func 解析调试覆盖(
        _ raw: String,
        日历 calendar: Calendar = 默认日历
    ) -> 节日主题类型? {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "off", "0", "false", "no", "none":
            return .无
        case "season", "christmas", "1", "true", "yes":
            return .圣诞(阶段: .圣诞季)
        case "eve", "24", "12-24":
            return .圣诞(阶段: .平安夜)
        case "day", "25", "12-25":
            return .圣诞(阶段: .圣诞节)
        default:
            let parts = lower.split(separator: "-")
            guard parts.count == 3,
                  let year = Int(parts[0]),
                  let month = Int(parts[1]),
                  let day = Int(parts[2]),
                  let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else {
                return nil
            }
            return 判定(日期: date, 日历: calendar, 调试覆盖: nil)
        }
    }

    nonisolated private static func 读取调试覆盖() -> String? {
        #if DEBUG
        if let value = UserDefaults.standard.string(forKey: 调试参数键), !value.isEmpty {
            return value
        }
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-\(调试参数键)") {
            let nextIndex = arguments.index(after: index)
            if nextIndex < arguments.endIndex, !arguments[nextIndex].hasPrefix("-") {
                return arguments[nextIndex]
            }
            return "season"
        }
        return nil
        #else
        return nil
        #endif
    }
}

/// 根视图全局强调色与跨午夜刷新修饰器。
/// 通过向 `.tint(_:)` 传入可选颜色保持根视图身份不变，避免跨天切换时重建页面状态。
private struct 节日主题全局着色修饰器: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    private var 主题 = 节日主题中心.shared

    private var 强调色: Color? {
        guard 主题.当前.是圣诞 else { return nil }
        return 暖金冬夜配色(colorScheme: colorScheme, contrast: colorSchemeContrast).主强调色
    }

    func body(content: Content) -> some View {
        content
            .tint(强调色)
            .onReceive(
                NotificationCenter.default
                    .publisher(for: .NSCalendarDayChanged)
                    .receive(on: RunLoop.main)
            ) { _ in
                主题.刷新()
            }
    }
}

extension View {
    /// 在圣诞节时间窗口内为界面注入“暖金冬夜”全局强调色，并在跨天时自动更新。
    func 节日主题全局着色() -> some View {
        modifier(节日主题全局着色修饰器())
    }
}
