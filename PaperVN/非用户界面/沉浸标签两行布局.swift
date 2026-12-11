import SwiftUI

/// 沉浸详情的两行标签。宽度变化（Sidebar 展开收起、转屏、台前调度）时换成新排版并交叉淡入淡出：
/// 直接让布局跟着动画的话，换行的标签会斜着穿过其他标签滑到新位置，放不下的标签也会从屏幕外飞进来。
struct 沉浸标签两行<Content: View>: View {
    var spacing: CGFloat = 8
    var forcePlaceMoreButton = false
    @ViewBuilder var content: Content

    @State private var 排版宽度: CGFloat?

    var body: some View {
        沉浸标签两行布局(
            spacing: spacing,
            forcePlaceMoreButton: forcePlaceMoreButton,
            排版宽度: 排版宽度
        ) {
            content
        }
        .id(排版宽度)
        .transition(.opacity)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            guard 排版宽度 != width else { return }
            if 排版宽度 == nil {
                排版宽度 = width
            } else {
                withAnimation(.easeInOut(duration: 0.3)) { 排版宽度 = width }
            }
        }
    }
}

struct 沉浸标签两行布局: Layout {
    var spacing: CGFloat = 8
    var forcePlaceMoreButton = false
    /// 指定时按这个宽度换行，不随实际宽度变化：旧的一组按原来的宽度淡出，不会先按新宽度重排一次
    var 排版宽度: CGFloat? = nil

    struct Cache {
        var sizes: [CGSize]
    }

    private struct Arrangement {
        var positions: [CGPoint?]
        var size: CGSize
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(sizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) -> CGSize {
        let idealWidth = cache.sizes.dropLast().reduce(CGFloat.zero) {
            $0 + $1.width + spacing
        }
        let width = proposal.width ?? max(idealWidth - spacing, 0)
        let result = arrangement(
            maxWidth: 排版宽度 ?? width,
            sizes: cache.sizes,
            forcePlaceMoreButton: forcePlaceMoreButton
        )

        return CGSize(
            width: proposal.width ?? result.size.width,
            height: result.size.height
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) {
        let result = arrangement(
            maxWidth: 排版宽度 ?? bounds.width,
            sizes: cache.sizes,
            forcePlaceMoreButton: forcePlaceMoreButton
        )

        for index in subviews.indices {
            guard let position = result.positions[index] else {
                subviews[index].place(
                    at: CGPoint(
                        x: bounds.minX - 10_000,
                        y: bounds.minY - 10_000
                    ),
                    proposal: ProposedViewSize(width: 0, height: 0)
                )
                continue
            }

            subviews[index].place(
                at: CGPoint(
                    x: bounds.minX + position.x,
                    y: bounds.minY + position.y
                ),
                proposal: ProposedViewSize(cache.sizes[index])
            )
        }
    }

    private func arrangement(
        maxWidth: CGFloat,
        sizes: [CGSize],
        forcePlaceMoreButton: Bool
    ) -> Arrangement {
        guard !sizes.isEmpty else {
            return Arrangement(positions: [], size: .zero)
        }

        let availableWidth = max(maxWidth, 0)
        let moreIndex = sizes.index(before: sizes.endIndex)
        var positions = Array<CGPoint?>(repeating: nil, count: sizes.count)
        var x: CGFloat = 0
        var y: CGFloat = 0
        var line = 0
        var lineHeight: CGFloat = 0
        var maximumX: CGFloat = 0
        var overflowed = false

        for index in sizes.indices where index != moreIndex {
            let size = sizes[index]
            if x > 0, x + size.width > availableWidth {
                guard line == 0 else {
                    overflowed = true
                    break
                }
                y += lineHeight + spacing
                x = 0
                line = 1
                lineHeight = 0
            }

            positions[index] = CGPoint(x: x, y: y)
            maximumX = max(maximumX, x + size.width)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }

        guard overflowed || forcePlaceMoreButton else {
            return Arrangement(
                positions: positions,
                size: CGSize(width: maximumX, height: y + lineHeight)
            )
        }

        positions = Array(repeating: nil, count: sizes.count)
        x = 0
        y = 0
        lineHeight = 0
        var index = sizes.startIndex

        while index < moreIndex {
            let size = sizes[index]
            if x > 0, x + size.width > availableWidth {
                break
            }
            positions[index] = CGPoint(x: x, y: y)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            index += 1
        }

        y += lineHeight + spacing
        x = 0
        lineHeight = 0
        let moreSize = sizes[moreIndex]

        while index < moreIndex {
            let size = sizes[index]
            let requiredWidth = x + size.width + spacing + moreSize.width
            guard requiredWidth <= availableWidth else { break }

            positions[index] = CGPoint(x: x, y: y)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            index += 1
        }

        let moreX = x
        positions[moreIndex] = CGPoint(x: moreX, y: y)
        maximumX = max(x, moreX + moreSize.width)

        return Arrangement(
            positions: positions,
            size: CGSize(
                width: maximumX,
                height: y + max(lineHeight, moreSize.height)
            )
        )
    }
}
