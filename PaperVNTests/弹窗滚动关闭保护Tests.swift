#if os(iOS)
import CoreGraphics
import Testing
@testable import PaperVN

struct 弹窗滚动关闭保护Tests {
    @Test func 侧滑起步有竖向抖动时仍放行() {
        let start = CGPoint(x: 36, y: 420)
        var 判定 = 弹窗拖动判定.跟踪(
            起点: start,
            最后位置: start,
            起于顶部: false,
            曾离开顶部: true,
            曾竖向上滑: false,
            起于前导边缘: false
        )

        // 起步轻微向上抖动（旧逻辑会在此永久锁死为“向上”，导致整次侧滑无反应）
        判定.移到(CGPoint(x: 39, y: 414))
        // 随后向右滑出
        let current = CGPoint(x: 90, y: 416)
        判定.移到(current)

        #expect(!判定.应拦截关闭(手指当前位置: current))
        // 抬手后按最后位置判定也不误拦
        #expect(!判定.应拦截关闭(手指当前位置: nil))
    }

    @Test func 前导边缘斜向侧滑无论是否在顶部都放行() {
        let start = CGPoint(x: 16, y: 400)
        var 判定 = 弹窗拖动判定.跟踪(
            起点: start,
            最后位置: start,
            起于顶部: false,
            曾离开顶部: true,
            曾竖向上滑: false,
            起于前导边缘: true
        )

        // 起步不到 12pt 时先放行
        #expect(!判定.应拦截关闭(手指当前位置: CGPoint(x: 18, y: 408)))

        // 带明显斜角的边缘侧滑（dx=+50, dy=+80）依然放行
        let diagonal = CGPoint(x: 66, y: 480)
        判定.移到(diagonal)
        #expect(!判定.应拦截关闭(手指当前位置: diagonal))
    }

    @Test func 从右向左划拦截关闭() {
        let start = CGPoint(x: 360, y: 420)
        var 判定 = 弹窗拖动判定.跟踪(
            起点: start,
            最后位置: start,
            起于顶部: true,
            曾离开顶部: false,
            曾竖向上滑: false,
            起于前导边缘: false
        )

        let swipedLeft = CGPoint(x: 240, y: 425)
        判定.移到(swipedLeft)
        #expect(判定.应拦截关闭(手指当前位置: swipedLeft))
        #expect(判定.应拦截关闭(手指当前位置: nil))
    }

    @Test func 从右到左布局仅放行从右向左侧滑() {
        let start = CGPoint(x: 360, y: 420)
        var 判定 = 弹窗拖动判定.跟踪(
            起点: start,
            最后位置: start,
            起于顶部: false,
            曾离开顶部: true,
            曾竖向上滑: false,
            起于前导边缘: true,
            从右到左布局: true
        )

        // RTL 下从右向左是返回方向：放行
        let backSwipe = CGPoint(x: 260, y: 430)
        判定.移到(backSwipe)
        #expect(!判定.应拦截关闭(手指当前位置: backSwipe))

        // RTL 下从左向右是反方向：拦截
        let reverseStart = CGPoint(x: 40, y: 420)
        var 反向判定 = 弹窗拖动判定.跟踪(
            起点: reverseStart,
            最后位置: reverseStart,
            起于顶部: true,
            曾离开顶部: false,
            曾竖向上滑: false,
            起于前导边缘: false,
            从右到左布局: true
        )
        let reverseSwipe = CGPoint(x: 160, y: 422)
        反向判定.移到(reverseSwipe)
        #expect(反向判定.应拦截关闭(手指当前位置: reverseSwipe))
    }

    @Test func 列表顶部下拉放行而中部下拉拦截() {
        let start = CGPoint(x: 200, y: 300)
        var 顶部判定 = 弹窗拖动判定.跟踪(
            起点: start,
            最后位置: start,
            起于顶部: true,
            曾离开顶部: false,
            曾竖向上滑: false,
            起于前导边缘: false
        )
        let pulled = CGPoint(x: 205, y: 440)
        顶部判定.移到(pulled)
        #expect(!顶部判定.应拦截关闭(手指当前位置: pulled))

        var 中部判定 = 弹窗拖动判定.跟踪(
            起点: start,
            最后位置: start,
            起于顶部: false,
            曾离开顶部: true,
            曾竖向上滑: false,
            起于前导边缘: false
        )
        中部判定.移到(pulled)
        #expect(中部判定.应拦截关闭(手指当前位置: pulled))
        #expect(中部判定.应拦截关闭(手指当前位置: nil))
    }

    @Test func 竖向上滑及先上滑再下拉均拦截() {
        let start = CGPoint(x: 200, y: 500)
        var 判定 = 弹窗拖动判定.跟踪(
            起点: start,
            最后位置: start,
            起于顶部: true,
            曾离开顶部: false,
            曾竖向上滑: false,
            起于前导边缘: false
        )

        // 竖向上滑拦截（防止近全屏缩放弹窗上滑误关）
        let up = CGPoint(x: 204, y: 440)
        判定.移到(up, 已离开顶部: true)
        #expect(判定.应拦截关闭(手指当前位置: up))

        // 不松手反向拉回顶部并继续下拉，仍应拦截
        let reversedDown = CGPoint(x: 202, y: 620)
        判定.移到(reversedDown, 已离开顶部: false)
        #expect(判定.应拦截关闭(手指当前位置: reversedDown))
    }

    @Test func 无移动时默认不误拦() {
        let start = CGPoint(x: 80, y: 400)
        let 判定 = 弹窗拖动判定.跟踪(
            起点: start,
            最后位置: start,
            起于顶部: false,
            曾离开顶部: true,
            曾竖向上滑: false,
            起于前导边缘: false
        )
        #expect(!判定.应拦截关闭(手指当前位置: start))
        #expect(!判定.应拦截关闭(手指当前位置: nil))
    }
}
#endif
