#if os(iOS)
import SwiftUI
import Testing
@testable import PaperVN

@MainActor
struct 资料库状态标签布局Tests {
    @Test(arguments: [DynamicTypeSize.large, .accessibility3])
    func 进度与特别篇随可用宽度换行(_ 字号: DynamicTypeSize) {
        let 标签 = 资料库状态标签(
            symbolName: "play.circle", title: "观看中",
            进度: "119/120", 已有资源: "116/120", 特别篇: .init(已看完: 9, 总数: 12)
        )
        let host = UIHostingController(rootView: 标签.dynamicTypeSize(字号))
        func 尺寸(_ 宽度: CGFloat) -> CGSize {
            host.sizeThatFits(in: CGSize(width: 宽度, height: 1000))
        }
        let 单行 = 尺寸(900)
        let 窄行 = 尺寸(150)
        #expect(窄行.width <= 151)
        #expect(窄行.height > 单行.height)
        #expect(尺寸(单行.width + 1).height == 单行.height)
    }

    @Test func 大字体下长状态名称可以独自换行() {
        let 标签 = 资料库状态标签(symbolName: "calendar", title: "Plan to Watch")
        let host = UIHostingController(rootView: 标签.dynamicTypeSize(.accessibility5))
        let 宽行 = host.sizeThatFits(in: CGSize(width: 600, height: 1000))
        let 窄行 = host.sizeThatFits(in: CGSize(width: 140, height: 1000))
        #expect(窄行.width <= 141)
        #expect(窄行.height > 宽行.height)
    }
}
#endif
