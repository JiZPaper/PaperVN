import Foundation
import Testing
@testable import PaperVN

/// Replay 的运动：页面时钟（暂停、离场）与跑马大字的位置函数（一直向左、速度连续、首尾相接）。
@Suite
struct Replay运动Tests {
    private let 屏宽 = 393.0
    private let 周期 = 89.2 * 6

    @Test func 时钟暂停时停住松开后接着走() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        var clock = Replay时钟(开始: start)
        #expect(clock.时间(start.addingTimeInterval(2)) == 2)
        clock.暂停于 = start.addingTimeInterval(2)
        #expect(clock.时间(start.addingTimeInterval(5)) == 2)
        // 松开：开始时间往后推暂停的时长
        clock.开始 = start.addingTimeInterval(3)
        clock.暂停于 = nil
        #expect(clock.时间(start.addingTimeInterval(5)) == 2)
    }

    @Test func 时钟还没开始时是负数离场后继续走() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        var clock = Replay时钟(开始: start)
        #expect(clock.时间(start.addingTimeInterval(-0.4)) < 0)
        #expect(clock.离场时间(start.addingTimeInterval(3)) == nil)
        clock.离场于 = start.addingTimeInterval(3)
        #expect(clock.时间(start.addingTimeInterval(3.5)) == 3.5)
        #expect(clock.离场时间(start.addingTimeInterval(3.5)) == 0.5)
    }

    @Test func 默认时钟是落定的样子() {
        // 页面之外使用时不做入场：时间早就过了
        #expect(Replay时钟().时间(.now) > 1000)
    }

    @Test func 离场平移匀加速一秒内移出一屏() {
        let half = Replay时钟.平移(经过: 0.4, 宽度: 393)
        let full = Replay时钟.平移(经过: 0.8, 宽度: 393)
        #expect(abs(full - half * 4) < 0.001)
        #expect(Replay时钟.平移(经过: Replay时钟.离场时长, 宽度: 393) > 393 + 170)
        // 宽屏上按比例加快，用同样的时间移出去
        #expect(abs(Replay时钟.平移(经过: 0.5, 宽度: 786) - Replay时钟.平移(经过: 0.5, 宽度: 393) * 2) < 0.001)
    }

    @Test func 带头一直向左而且越来越慢直到匀速() {
        // 实测 Apple 的入场：带着速度进来，按指数衰减慢下来，最后只剩匀速漂移
        var previous = Replay运动.带头(0, 屏宽: 屏宽, 停在: 0.3, 速度: 48)
        var previousSpeed = Double.infinity
        for frame in 1...120 {
            let x = Replay运动.带头(Double(frame) / 60, 屏宽: 屏宽, 停在: 0.3, 速度: 48)
            let speed = (previous - x) * 60
            #expect(speed > 47.9)
            #expect(speed <= previousSpeed + 0.001)
            previous = x
            previousSpeed = speed
        }
        #expect(abs(previousSpeed - 48) < 2)
    }

    @Test func 移出左边后首尾相接地循环() {
        let raw = Replay运动.带头(40, 屏宽: 屏宽, 停在: 0.3, 速度: 48)
        let looped = Replay运动.循环(raw, 周期: 周期)
        #expect(looped <= 0)
        #expect(looped > -周期)
        // 循环前后画面一样：位移只差整数个周期
        let cycles = (looped - raw) / 周期
        #expect(abs(cycles - cycles.rounded()) < 0.0001)
    }
}
