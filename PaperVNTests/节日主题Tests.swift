import Foundation
import SwiftUI
import Testing
@testable import PaperVN

struct 节日主题Tests {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600) ?? .current
        return cal
    }

    private func date(year: Int = 2026, month: Int, day: Int, hour: Int = 12, minute: Int = 0) throws -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return try #require(calendar.date(from: components))
    }

    @Test func 圣诞日期窗口边界判定() throws {
        #expect(节日主题中心.判定(日期: try date(month: 12, day: 14, hour: 23, minute: 59), 日历: calendar) == .无)
        #expect(节日主题中心.判定(日期: try date(month: 12, day: 15, hour: 0, minute: 0), 日历: calendar) == .圣诞(阶段: .圣诞季))
        #expect(节日主题中心.判定(日期: try date(month: 12, day: 23, hour: 23, minute: 59), 日历: calendar) == .圣诞(阶段: .圣诞季))
        #expect(节日主题中心.判定(日期: try date(month: 12, day: 24, hour: 0, minute: 0), 日历: calendar) == .圣诞(阶段: .平安夜))
        #expect(节日主题中心.判定(日期: try date(month: 12, day: 24, hour: 23, minute: 59), 日历: calendar) == .圣诞(阶段: .平安夜))
        #expect(节日主题中心.判定(日期: try date(month: 12, day: 25, hour: 0, minute: 0), 日历: calendar) == .圣诞(阶段: .圣诞节))
        #expect(节日主题中心.判定(日期: try date(month: 12, day: 25, hour: 23, minute: 59), 日历: calendar) == .圣诞(阶段: .圣诞节))
        #expect(节日主题中心.判定(日期: try date(month: 12, day: 26, hour: 12, minute: 0), 日历: calendar) == .圣诞(阶段: .圣诞季))
        #expect(节日主题中心.判定(日期: try date(month: 12, day: 27, hour: 23, minute: 59), 日历: calendar) == .圣诞(阶段: .圣诞季))
        #expect(节日主题中心.判定(日期: try date(month: 12, day: 28, hour: 0, minute: 0), 日历: calendar) == .无)
        #expect(节日主题中心.判定(日期: try date(month: 1, day: 1), 日历: calendar) == .无)
        #expect(节日主题中心.判定(日期: try date(month: 7, day: 15), 日历: calendar) == .无)
    }

    @Test func 调试覆盖参数解析() throws {
        let nonChristmas = try date(month: 6, day: 1)
        let christmasDay = try date(month: 12, day: 25)

        #expect(节日主题中心.判定(日期: nonChristmas, 日历: calendar, 调试覆盖: "season") == .圣诞(阶段: .圣诞季))
        #expect(节日主题中心.判定(日期: nonChristmas, 日历: calendar, 调试覆盖: "1") == .圣诞(阶段: .圣诞季))
        #expect(节日主题中心.判定(日期: nonChristmas, 日历: calendar, 调试覆盖: "eve") == .圣诞(阶段: .平安夜))
        #expect(节日主题中心.判定(日期: nonChristmas, 日历: calendar, 调试覆盖: "24") == .圣诞(阶段: .平安夜))
        #expect(节日主题中心.判定(日期: nonChristmas, 日历: calendar, 调试覆盖: "day") == .圣诞(阶段: .圣诞节))
        #expect(节日主题中心.判定(日期: nonChristmas, 日历: calendar, 调试覆盖: "25") == .圣诞(阶段: .圣诞节))
        #expect(节日主题中心.判定(日期: nonChristmas, 日历: calendar, 调试覆盖: "2026-12-24") == .圣诞(阶段: .平安夜))
        #expect(节日主题中心.判定(日期: nonChristmas, 日历: calendar, 调试覆盖: "2026-12-25") == .圣诞(阶段: .圣诞节))
        #expect(节日主题中心.判定(日期: christmasDay, 日历: calendar, 调试覆盖: "2026-12-28") == .无)
        #expect(节日主题中心.判定(日期: christmasDay, 日历: calendar, 调试覆盖: "off") == .无)
        // 无效覆盖值回退到实际日期判断
        #expect(节日主题中心.判定(日期: christmasDay, 日历: calendar, 调试覆盖: "unknown") == .圣诞(阶段: .圣诞节))
    }

    #if DEBUG
    @Test func Debug构建默认生效圣诞主题() throws {
        #expect(节日主题中心.当前判定(日期: try date(month: 6, day: 1), 日历: calendar) == .圣诞(阶段: .圣诞季))
        #expect(节日主题中心.当前判定(日期: try date(month: 12, day: 24), 日历: calendar) == .圣诞(阶段: .平安夜))
        #expect(节日主题中心.当前判定(日期: try date(month: 12, day: 25), 日历: calendar) == .圣诞(阶段: .圣诞节))
    }
    #endif

    @Test @MainActor func 平安夜与圣诞节Today问候() throws {
        let daytime = try date(month: 12, day: 24, hour: 15)
        let lateNight = try date(month: 12, day: 24, hour: 1)
        let christmasNoon = try date(month: 12, day: 25, hour: 12)
        let christmasNight = try date(month: 12, day: 25, hour: 23)
        let seasonDay = try date(month: 12, day: 20, hour: 9)

        let eveDayOptions = Today问候.候选(小时: 15, 圣诞阶段: .平安夜)
        #expect(eveDayOptions.contains(.平安夜好))
        #expect(eveDayOptions.contains(.平安夜安安))

        let eveNightOptions = Today问候.候选(小时: 1, 圣诞阶段: .平安夜)
        #expect(eveNightOptions.contains(.平安夜还没睡))

        let dayOptions = Today问候.候选(小时: 12, 圣诞阶段: .圣诞节)
        #expect(dayOptions == [.圣诞快乐])

        let nightOptions = Today问候.候选(小时: 23, 圣诞阶段: .圣诞节)
        #expect(nightOptions.contains(.圣诞夜安安))
        #expect(nightOptions.contains(.圣诞快乐))

        // 未登录时的平安夜与圣诞节问候
        let eveGreeting = Today问候.选择(daytime, 圣诞阶段: .平安夜)
        #expect(Today问候.文本(eveGreeting, 名字: nil, 时间: daytime) == String(localized: "平安夜好。"))
        #expect(Today问候.文本(.平安夜还没睡, 名字: nil, 时间: lateNight) == String(localized: "平安夜好。"))

        let christmasGreeting = Today问候.选择(christmasNoon, 圣诞阶段: .圣诞节)
        #expect(Today问候.文本(christmasGreeting, 名字: nil, 时间: christmasNoon) == String(localized: "圣诞快乐。"))
        #expect(Today问候.文本(.圣诞夜安安, 名字: nil, 时间: christmasNight) == String(localized: "圣诞快乐。"))

        // 登录后带名字的问候
        #expect(Today问候.文本(.平安夜好, 名字: "Paper", 时间: daytime).contains("Paper"))
        #expect(Today问候.文本(.平安夜还没睡, 名字: "Paper", 时间: lateNight).contains("Paper"))
        #expect(Today问候.文本(.圣诞快乐, 名字: "Paper", 时间: christmasNoon).contains("Paper"))
        #expect(Today问候.文本(.圣诞夜安安, 名字: "Paper", 时间: christmasNight).contains("Paper"))

        // 非平安夜/圣诞节（如12月20日圣诞季）保持日常问候
        let regularOptions = Today问候.候选(小时: 9, 圣诞阶段: .圣诞季)
        #expect(!regularOptions.contains(.平安夜好))
        #expect(!regularOptions.contains(.圣诞快乐))
        let regularChoice = Today问候.选择(seasonDay, 圣诞阶段: .圣诞季)
        #expect(regularOptions.contains(regularChoice))
    }

    @Test func 详情液态玻璃圣诞色调适配() {
        let lightPalette = 暖金冬夜配色(colorScheme: .light, contrast: .standard)
        let darkPalette = 暖金冬夜配色(colorScheme: .dark, contrast: .standard)

        // 减少使用模式不注入液态玻璃色调
        #expect(lightPalette.详情液态玻璃色调(appearance: .reduced, sample: nil, fallbackTint: nil) == nil)
        #expect(darkPalette.详情液态玻璃色调(appearance: .reduced, sample: nil, fallbackTint: nil) == nil)

        // 透明模式与色调模式均返回有效圣诞玻璃色调
        #expect(lightPalette.详情液态玻璃色调(appearance: .clear, sample: nil, fallbackTint: nil) != nil)
        #expect(darkPalette.详情液态玻璃色调(appearance: .clear, sample: nil, fallbackTint: nil) != nil)
        #expect(lightPalette.详情液态玻璃色调(appearance: .standard, sample: nil, fallbackTint: nil) != nil)
        #expect(darkPalette.详情液态玻璃色调(appearance: .standard, sample: nil, fallbackTint: nil) != nil)

        // 有取样补偿时保持明暗方向（黑底配白字用深色暗玻，白底配黑字用亮色暖玻）
        let stats = 沉浸取样亮度统计(p10: 0.2, p50: 0.5, p90: 0.8, 样本数: 10)
        let darkGlassTint = 沉浸详情玻璃色调(明暗: .black, 不透明度: 0.4)
        let darkSample = 沉浸玻璃文字取样结果(
            usesDarkText: false,
            groupUsesDarkText: false,
            needsContrastShadow: false,
            glassTint: darkGlassTint,
            亮度统计: stats
        )
        let resolvedDark = darkPalette.详情液态玻璃色调(appearance: .clear, sample: darkSample, fallbackTint: nil)?
            .resolve(in: EnvironmentValues())
        #expect((resolvedDark?.red ?? 1) < 0.4)
        #expect((resolvedDark?.opacity ?? 0) >= 0.4)

        let lightGlassTint = 沉浸详情玻璃色调(明暗: .white, 不透明度: 0.45)
        let lightSample = 沉浸玻璃文字取样结果(
            usesDarkText: true,
            groupUsesDarkText: true,
            needsContrastShadow: false,
            glassTint: lightGlassTint,
            亮度统计: stats
        )
        let resolvedLight = lightPalette.详情液态玻璃色调(appearance: .clear, sample: lightSample, fallbackTint: nil)?
            .resolve(in: EnvironmentValues())
        #expect((resolvedLight?.red ?? 0) > 0.85)
        #expect((resolvedLight?.opacity ?? 0) >= 0.45)
    }

    @Test func 卡片动态积雪高度场堆积与抖落() {
        var field = 卡片雪堆高度场(列数: 44, 最大高度: 12, 种子: 42)
        #expect(field.平均高度 == 0)

        field.预热初始薄雪(步数: 5)
        let afterWarmup = field.平均高度
        #expect(afterWarmup > 0)
        #expect(field.最高高度 <= field.最大高度)

        for _ in 0..<60 {
            field.落雪一拍(粒数: 3, 增量倍率: 1.0)
        }
        #expect(field.平均高度 > afterWarmup)
        #expect(field.最高高度 <= field.最大高度)

        let iosPath = field.生成顶沿路径(宽度: 350, 容器高度: 40, 圆角: 26, 相位偏移: 7, 向上为正: false)
        let macPath = field.生成顶沿路径(宽度: 420, 容器高度: 40, 圆角: 16, 相位偏移: 13, 向上为正: true)
        #expect(!iosPath.isEmpty)
        #expect(!macPath.isEmpty)

        let centerBefore = field.高度[field.列数 / 2]
        let swept = field.局部拨开(归一化横坐标: 0.5, 半径列数: 3, 力度: 0.55)
        #expect(swept > 0)
        #expect(field.高度[field.列数 / 2] < centerBefore)

        let beforeScroll = field.平均高度
        let scrollIntensity = field.滑动抖落(速度: 56)
        #expect(scrollIntensity > 0)
        #expect(field.平均高度 < beforeScroll)

        let beforeShake = field.平均高度
        let shakeIntensity = field.晃动震散()
        #expect(shakeIntensity > 0)
        #expect(field.平均高度 < beforeShake * 0.3)
    }
}
