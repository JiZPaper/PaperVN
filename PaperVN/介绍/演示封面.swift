import SwiftUI

/// 两套介绍都按实际排版宽度裁切封面；不指定宽度时由书架分配空间。
struct 演示封面: View {
    var 颜色: Color = .secondary
    var 符号 = "book.closed"
    var 图片: String?
    var 宽度: CGFloat? = nil

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var 宽高比: CGFloat { 列表封面布局.宽度 / 列表封面布局.高度 }
    #else
    private var 宽高比: CGFloat { Mac封面.默认宽高比 }
    #endif

    var body: some View {
        Color.clear
            .aspectRatio(宽高比, contentMode: .fit)
            .overlay {
                GeometryReader { bounds in
                    let width = bounds.size.width
                    #if os(iOS)
                    let radius = 列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass) * width / 列表封面布局.宽度
                    #else
                    let radius = 宽度 == nil ? Mac圆角.卡片 : Mac圆角.小封面
                    #endif
                    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                    shape.fill(颜色.gradient)
                        .overlay {
                            if let 图片 {
                                Image(decorative: 图片)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Image(systemName: 符号)
                                    .font(.system(size: width * 0.38, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.92))
                            }
                        }
                        .clipShape(shape)
                        #if os(macOS)
                        .overlay { shape.strokeBorder(.separator.opacity(0.6), lineWidth: 0.5) }
                        #endif
                }
            }
            .frame(width: 宽度)
            .accessibilityHidden(true)
    }
}
