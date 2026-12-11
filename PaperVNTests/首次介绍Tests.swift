import Foundation
import Testing
@testable import PaperVN

@MainActor
struct 首次介绍Tests {
    @Test func 中断引导后仍能完成设置() throws {
        let name = "PaperVNTests.Onboarding.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        首次使用.准备(defaults: defaults)
        #expect(开屏介绍.下一项(defaults: defaults) == .首次设置)

        // 模拟首屏显示后退出。下次启动已有区域设置，仍应继续引导。
        PaperVNConnect自动策略.准备初始状态(defaults: defaults)
        defaults.set("英语", forKey: "preferredTitleLang")
        首次使用.准备(defaults: defaults)
        #expect(开屏介绍.下一项(defaults: defaults) == .首次设置)

        开屏介绍.首次设置.完成(defaults: defaults)
        首次使用.准备(defaults: defaults)
        #expect(defaults.string(forKey: "preferredTitleLang") == "英语")
        #if os(iOS)
        #expect(开屏介绍.下一项(defaults: defaults) == .延迟免费)
        开屏介绍.延迟免费.完成(defaults: defaults)
        #endif
        #expect(开屏介绍.下一项(defaults: defaults) == nil)
    }

    @Test func 旧用户跳过引导并保留版本介绍() throws {
        let name = "PaperVNTests.Onboarding.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        // 旧版即使没读过任何弹窗，也会在启动时留下这个标记。
        PaperVNConnect自动策略.准备初始状态(defaults: defaults)
        首次使用.准备(defaults: defaults)
        #expect(defaults.bool(forKey: 首次使用.已完成键))
        #expect(defaults.string(forKey: 新功能介绍.已读修订号键) == nil)

        #if os(iOS)
        #expect(开屏介绍.下一项(defaults: defaults) == .延迟免费)
        开屏介绍.延迟免费.完成(defaults: defaults)
        #expect(开屏介绍.下一项(defaults: defaults) == .新功能)
        开屏介绍.新功能.完成(defaults: defaults)
        #endif
        #expect(开屏介绍.下一项(defaults: defaults) == nil)
        defaults.set("2026.10", forKey: 新功能介绍.已读修订号键)
        #expect(新功能介绍.应显示(defaults: defaults))
    }
}
