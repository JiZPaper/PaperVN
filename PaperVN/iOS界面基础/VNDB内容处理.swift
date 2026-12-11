import SwiftUI
import Combine
import CoreText
import ImageIO
import UIKit

enum 沉浸封面拖动参数 {
    static let 展开阈值: CGFloat = 180
    static let 收起阈值: CGFloat = 180
    static let 回弹交接余量: CGFloat = 12
    static let 滚动交接余量: CGFloat = 12
    static let 投影时长: CGFloat = 0.25
}

/// 详情页记录封面手势是否进行中、是否已展开。不可观察，改动不会触发视图刷新。
final class 沉浸封面交互记录 {
    var 手势进行中 = false
    var 已展开 = false
}

struct 沉浸封面拖动上下文 {
    let progress: CGFloat
    let progressBinding: Binding<CGFloat>
    let isExpanded: Bool
    let bounceOffset: CGFloat
    let onExpansionChanged: (Bool) -> Void
    let onBounceChanged: (CGFloat, Bool) -> Void
    let onGestureActivityChanged: (Bool) -> Void
}

struct 沉浸封面详情内容<Header: View, Content: View>: View {
    let header: (沉浸封面拖动上下文) -> Header
    let content: Content
    let onGestureActivityChanged: (Bool) -> Void
    /// 内容是否懒加载。内容只有几个分区、各分区高度差别又大时传 false：
    /// 懒加载堆栈会回收滚出屏幕的分区并按估算高度占位，估算和实际差一截时，滚动中内容会突然跳动。
    let lazilyLoadsContent: Bool

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @State private var bounceOffset: CGFloat = 0
    @State private var isExpanded = false

    init(
        lazilyLoadsContent: Bool = true,
        onGestureActivityChanged: @escaping (Bool) -> Void = { _ in },
        @ViewBuilder header: @escaping (沉浸封面拖动上下文) -> Header,
        @ViewBuilder content: () -> Content
    ) {
        self.header = header
        self.content = content()
        self.onGestureActivityChanged = onGestureActivityChanged
        self.lazilyLoadsContent = lazilyLoadsContent
    }

    var body: some View {
        // 头部不放进 LazyVStack：下拉封面时头部高度逐帧变化，懒加载堆栈里后面的内容跟不上，
        // 会短暂冲到信息卡片下面。
        VStack(alignment: .leading, spacing: 24) {
            沉浸封面详情头部(
                header: header,
                bounceOffset: bounceOffset,
                isExpanded: isExpanded,
                onExpansionChanged: setExpanded,
                onBounceChanged: updateBounce,
                onGestureActivityChanged: onGestureActivityChanged
            )
            if lazilyLoadsContent {
                LazyVStack(alignment: .leading, spacing: 24) {
                    content
                }
            } else {
                VStack(alignment: .leading, spacing: 24) {
                    content
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 32)
        .offset(y: bounceOffset)
    }

    private func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        isExpanded = expanded
    }

    private func updateBounce(_ offset: CGFloat, settles: Bool) {
        guard bounceOffset != offset else { return }
        if settles {
            withAnimation(
                reduceMotion
                    ? nil
                    : .spring(response: 0.34, dampingFraction: 0.86)
            ) {
                bounceOffset = offset
            }
        } else {
            var transaction = Transaction()
            transaction.animation = nil
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                bounceOffset = offset
            }
        }
    }
}

private struct 沉浸封面详情头部<Header: View>: View {
    let header: (沉浸封面拖动上下文) -> Header
    let bounceOffset: CGFloat
    let isExpanded: Bool
    let onExpansionChanged: (Bool) -> Void
    let onBounceChanged: (CGFloat, Bool) -> Void
    let onGestureActivityChanged: (Bool) -> Void

    @State private var progress: CGFloat = 0

    var body: some View {
        let context = 沉浸封面拖动上下文(
            progress: progress,
            progressBinding: $progress,
            isExpanded: isExpanded,
            bounceOffset: bounceOffset,
            onExpansionChanged: onExpansionChanged,
            onBounceChanged: onBounceChanged,
            onGestureActivityChanged: onGestureActivityChanged
        )

        header(context)
    }

}

struct 沉浸封面拖动图层<Content: View>: View {
    let isExpanded: Bool
    let hasImage: Bool
    let onExpansionChanged: (Bool) -> Void
    let onBounceChanged: (CGFloat, Bool) -> Void
    let onGestureActivityChanged: (Bool) -> Void
    let onTap: (() -> Void)?
    let content: (CGFloat) -> Content

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @Binding private var progress: CGFloat
    @State private var gestureIsActive = false
    @State private var gestureActivityGeneration = 0
    @State private var gestureStartedExpanded = false
    @State private var gestureThresholdCommitted = false

    init(
        isExpanded: Bool,
        hasImage: Bool,
        progress: Binding<CGFloat>,
        onExpansionChanged: @escaping (Bool) -> Void,
        onBounceChanged: @escaping (CGFloat, Bool) -> Void = { _, _ in },
        onGestureActivityChanged: @escaping (Bool) -> Void = { _ in },
        onTap: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (CGFloat) -> Content
    ) {
        self.isExpanded = isExpanded
        self.hasImage = hasImage
        self._progress = progress
        self.onExpansionChanged = onExpansionChanged
        self.onBounceChanged = onBounceChanged
        self.onGestureActivityChanged = onGestureActivityChanged
        self.onTap = onTap
        self.content = content
    }

    @ViewBuilder
    var body: some View {
        if hasImage {
            content(progress)
                .contentShape(Rectangle())
                .onTapGesture {
                    onTap?()
                }
                .background {
                    沉浸封面滚动拖动监听器(
                        isExpanded: isExpanded,
                        onBegan: beginGesture,
                        onChanged: updateProgress,
                        onEnded: finish,
                        onBounceChanged: onBounceChanged
                    )
                }
                .onAppear {
                    setProgress(isExpanded ? 1 : 0)
                }
        } else {
            content(0)
        }
    }

    private func beginGesture() {
        gestureActivityGeneration += 1
        gestureIsActive = true
        onGestureActivityChanged(true)
        gestureStartedExpanded = isExpanded
        gestureThresholdCommitted = false
    }

    private func updateProgress(for translation: CGSize) -> Bool {
        guard hasImage else { return false }

        let vertical = translation.height
        if gestureStartedExpanded {
            let nextProgress = min(
                max(
                    1 + vertical / 沉浸封面拖动参数.收起阈值,
                    0
                ),
                1
            )
            setProgress(nextProgress, immediately: true)
            return true
        }

        if gestureThresholdCommitted {
            let nextProgress = min(
                max(
                    vertical / 沉浸封面拖动参数.展开阈值,
                    0
                ),
                1
            )
            setProgress(nextProgress, immediately: true)
            return true
        }

        guard abs(vertical) > abs(translation.width) * 1.15 else {
            return false
        }

        guard vertical >= 沉浸封面拖动参数.展开阈值 else {
            return false
        }

        gestureThresholdCommitted = true
        withAnimation(
            reduceMotion
                ? nil
                : .spring(response: 0.34, dampingFraction: 0.86)
        ) {
            setProgress(1)
        }
        return true
    }

    private func finish(
        translation: CGSize,
        projectedTranslation: CGSize
    ) -> Bool {
        guard hasImage else { return false }

        let projectedProgress: CGFloat
        if gestureStartedExpanded {
            projectedProgress = min(
                max(
                    1 + projectedTranslation.height
                        / 沉浸封面拖动参数.收起阈值,
                    0
                ),
                1
            )
        } else {
            projectedProgress = min(
                max(
                    projectedTranslation.height
                        / 沉浸封面拖动参数.展开阈值,
                    0
                ),
                1
            )
        }
        let shouldExpand = gestureStartedExpanded
            ? projectedProgress >= 0.5
            : gestureThresholdCommitted && projectedProgress >= 0.5
        gestureIsActive = false
        gestureActivityGeneration += 1
        let activityGeneration = gestureActivityGeneration

        withAnimation(
            reduceMotion
                ? nil
                : .spring(response: 0.34, dampingFraction: 0.86),
            completionCriteria: .logicallyComplete
        ) {
            setProgress(shouldExpand ? 1 : 0)
            if shouldExpand != isExpanded {
                onExpansionChanged(shouldExpand)
            }
        } completion: {
            guard self.gestureActivityGeneration == activityGeneration,
                  !self.gestureIsActive else {
                return
            }
            self.onGestureActivityChanged(false)
        }
        gestureStartedExpanded = false
        gestureThresholdCommitted = false
        return shouldExpand
    }

    private func setProgress(
        _ nextProgress: CGFloat,
        immediately: Bool = false
    ) {
        let clampedProgress = min(max(nextProgress, 0), 1)
        guard progress != clampedProgress else { return }
        if immediately {
            var transaction = Transaction()
            transaction.animation = nil
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                progress = clampedProgress
            }
        } else {
            progress = clampedProgress
        }
    }
}

private struct 沉浸封面滚动拖动监听器: UIViewRepresentable {
    let isExpanded: Bool
    let onBegan: () -> Void
    let onChanged: (CGSize) -> Bool
    let onEnded: (CGSize, CGSize) -> Bool
    let onBounceChanged: (CGFloat, Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isExpanded: isExpanded,
            onBegan: onBegan,
            onChanged: onChanged,
            onEnded: onEnded,
            onBounceChanged: onBounceChanged
        )
    }

    func makeUIView(context: Context) -> 沉浸封面滚动监听视图 {
        沉浸封面滚动监听视图 {
            context.coordinator.attach(to: $0)
        }
    }

    func updateUIView(
        _ view: 沉浸封面滚动监听视图,
        context: Context
    ) {
        context.coordinator.isExpanded = isExpanded
        context.coordinator.onBegan = onBegan
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
        context.coordinator.onBounceChanged = onBounceChanged
        context.coordinator.attach(to: view)
    }

    static func dismantleUIView(
        _ view: 沉浸封面滚动监听视图,
        coordinator: Coordinator
    ) {
        coordinator.detach()
    }

    final class 沉浸封面滚动监听视图: UIView {
        let onHierarchyChanged: (UIView) -> Void

        init(onHierarchyChanged: @escaping (UIView) -> Void) {
            self.onHierarchyChanged = onHierarchyChanged
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            isOpaque = false
        }

        required init?(coder: NSCoder) {
            nil
        }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            onHierarchyChanged(self)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onHierarchyChanged(self)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            onHierarchyChanged(self)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isExpanded: Bool
        var onBegan: () -> Void
        var onChanged: (CGSize) -> Bool
        var onEnded: (CGSize, CGSize) -> Bool
        var onBounceChanged: (CGFloat, Bool) -> Void
        var gestureStartedExpanded = false
        var coverOwnsGesture = false
        var nativeScrollPanIsDisabled = false
        var collapsedNativeBounceIsActive = false
        var collapsedRecoveryAnchor: CGFloat?
        var currentCoverTranslation: CGFloat = 0
        var lastReportedBounceOffset: CGFloat = 0
        /// 过展开阈值时的触感。手势开始就预热，过阈值时在手势回调里直接触发：
        /// 用 sensoryFeedback 要等下一次视图刷新，正好赶上展开动画重绘封面，震动会时早时晚。
        var expansionFeedback: UIImpactFeedbackGenerator?
        weak var panGestureRecognizer: UIPanGestureRecognizer?
        weak var scrollView: UIScrollView?

        init(
            isExpanded: Bool,
            onBegan: @escaping () -> Void,
            onChanged: @escaping (CGSize) -> Bool,
            onEnded: @escaping (CGSize, CGSize) -> Bool,
            onBounceChanged: @escaping (CGFloat, Bool) -> Void
        ) {
            self.isExpanded = isExpanded
            self.onBegan = onBegan
            self.onChanged = onChanged
            self.onEnded = onEnded
            self.onBounceChanged = onBounceChanged
        }

        func attach(to view: UIView) {
            guard let nextScrollView = enclosingScrollView(from: view) else {
                return
            }

            guard nextScrollView !== scrollView else { return }
            detach()

            let pan = UIPanGestureRecognizer(
                target: self,
                action: #selector(handlePan(_:))
            )
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = false
            pan.delegate = self
            nextScrollView.addGestureRecognizer(pan)
            panGestureRecognizer = pan
            scrollView = nextScrollView
        }

        func detach() {
            restoreScrollPanIfNeeded()
            if let panGestureRecognizer {
                panGestureRecognizer.view?.removeGestureRecognizer(
                    panGestureRecognizer
                )
            }
            resetGestureState()
            panGestureRecognizer = nil
            scrollView = nil
        }

        func gestureRecognizerShouldBegin(
            _ gestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let scrollView = pan.view as? UIScrollView else {
                return false
            }
            let velocity = pan.velocity(in: scrollView.superview)
            guard abs(velocity.y) > abs(velocity.x) * 1.15 else {
                return false
            }

            let topOffset = -scrollView.adjustedContentInset.top
            // 展开时向下拉也由封面手势接管（自己做橡皮筋回弹）：
            // 交给系统滚动的话，先下拉再上移会直接把展开的封面滚上去，且不会收起
            if isExpanded {
                return true
            }
            let topDistance = scrollView.contentOffset.y - topOffset
            guard topDistance <= 24 else {
                return false
            }
            return velocity.y > 0
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard let scrollPan = scrollView?.panGestureRecognizer else {
                return false
            }
            return gestureRecognizer === scrollPan
                || otherGestureRecognizer === scrollPan
        }

        @objc
        func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let scrollView = recognizer.view as? UIScrollView else {
                return
            }
            let translationPoint = recognizer.translation(
                in: scrollView.superview
            )
            let translation = CGSize(
                width: translationPoint.x,
                height: translationPoint.y
            )

            switch recognizer.state {
            case .began:
                resetGestureState()
                gestureStartedExpanded = isExpanded
                coverOwnsGesture = gestureStartedExpanded
                currentCoverTranslation = translation.height
                if !gestureStartedExpanded {
                    let feedback = UIImpactFeedbackGenerator(style: .medium, view: scrollView)
                    feedback.prepare()
                    expansionFeedback = feedback
                }
                reportBounceOffset(0, settles: false)
                onBegan()

                if coverOwnsGesture {
                    let topOffset = -scrollView.adjustedContentInset.top
                    scrollView.setContentOffset(
                        CGPoint(
                            x: scrollView.contentOffset.x,
                            y: topOffset
                        ),
                        animated: false
                    )
                    disableScrollPanIfNeeded(in: scrollView)
                }
                _ = onChanged(translation)
            case .changed:
                if gestureStartedExpanded {
                    currentCoverTranslation = translation.height
                    _ = onChanged(translation)
                    updateExpandedGestureScrollPosition(
                        translation: translation.height,
                        in: scrollView
                    )
                } else {
                    updateCollapsedGesture(
                        translation: translation,
                        velocity: recognizer.velocity(
                            in: scrollView.superview
                        ).y,
                        in: scrollView
                    )
                }
            case .ended:
                let velocity = recognizer.velocity(in: scrollView.superview)
                let projectedNativeBounceTranslation =
                    沉浸封面拖动参数.展开阈值
                    + velocity.y * 沉浸封面拖动参数.投影时长
                let capturesUpwardFling = !gestureStartedExpanded
                    && collapsedNativeBounceIsActive
                    && projectedNativeBounceTranslation
                        < 沉浸封面拖动参数.展开阈值 * 0.5
                if capturesUpwardFling {
                    collapsedNativeBounceIsActive = false
                    currentCoverTranslation = 沉浸封面拖动参数.展开阈值
                    stopNativeScrollAtTop(in: scrollView)
                }
                let nativeScrollOwnsEnding = !gestureStartedExpanded
                    && (!coverOwnsGesture || collapsedNativeBounceIsActive)
                let endingTranslation = CGSize(
                    width: translation.width,
                    height: currentCoverTranslation
                )
                let projectedTranslation = CGSize(
                    width: endingTranslation.width
                        + velocity.x * 沉浸封面拖动参数.投影时长,
                    height: collapsedNativeBounceIsActive
                        ? 沉浸封面拖动参数.展开阈值
                        : endingTranslation.height
                            + velocity.y * 沉浸封面拖动参数.投影时长
                )
                let shouldExpand = onEnded(
                    endingTranslation,
                    projectedTranslation
                )
                reportBounceOffset(0, settles: true)
                if !nativeScrollOwnsEnding {
                    settleScrollPosition(
                        shouldExpand: shouldExpand,
                        in: scrollView
                    )
                }
                restoreScrollPanIfNeeded()
                resetGestureState()
            case .cancelled, .failed:
                let endingTranslation = CGSize(
                    width: translation.width,
                    height: currentCoverTranslation
                )
                let shouldExpand = onEnded(
                    endingTranslation,
                    endingTranslation
                )
                reportBounceOffset(0, settles: true)
                let nativeScrollOwnsEnding = !gestureStartedExpanded
                    && (!coverOwnsGesture || collapsedNativeBounceIsActive)
                if !nativeScrollOwnsEnding {
                    settleScrollPosition(
                        shouldExpand: shouldExpand,
                        in: scrollView
                    )
                }
                restoreScrollPanIfNeeded()
                resetGestureState()
            default:
                break
            }
        }

        private func updateExpandedGestureScrollPosition(
            translation: CGFloat,
            in scrollView: UIScrollView
        ) {
            let topOffset = -scrollView.adjustedContentInset.top
            let contentOffset: CGFloat

            let scrollStart = 沉浸封面拖动参数.收起阈值
                + 沉浸封面拖动参数.滚动交接余量
            if translation < -scrollStart {
                contentOffset = -translation
                    - scrollStart
                reportBounceOffset(0, settles: false)
            } else if translation > 沉浸封面拖动参数.回弹交接余量 {
                contentOffset = 0
                reportBounceOffset(
                    rubberBandDistance(
                        translation
                            - 沉浸封面拖动参数.回弹交接余量,
                        dimension: scrollView.bounds.height
                    ),
                    settles: false
                )
            } else {
                contentOffset = 0
                reportBounceOffset(0, settles: false)
            }

            setScrollOffset(topOffset + contentOffset, in: scrollView)
        }

        private func updateCollapsedGesture(
            translation: CGSize,
            velocity: CGFloat,
            in scrollView: UIScrollView
        ) {
            if !coverOwnsGesture {
                currentCoverTranslation = translation.height
                // 触感引擎预热只能维持几秒，慢拖时到阈值前会变冷，震动就会延迟。
                // 接近阈值时再预热一次，保证过阈值那一刻引擎是热的。
                if translation.height >= 沉浸封面拖动参数.展开阈值 * 0.5 {
                    expansionFeedback?.prepare()
                }
                guard onChanged(translation) else { return }
                expansionFeedback?.impactOccurred()
                expansionFeedback = nil
                coverOwnsGesture = true
                collapsedNativeBounceIsActive = true
                currentCoverTranslation = 沉浸封面拖动参数.展开阈值
                return
            }

            let topOffset = -scrollView.adjustedContentInset.top
            if collapsedNativeBounceIsActive {
                currentCoverTranslation = 沉浸封面拖动参数.展开阈值
                _ = onChanged(
                    CGSize(
                        width: translation.width,
                        height: currentCoverTranslation
                    )
                )

                guard velocity < 0,
                      scrollView.contentOffset.y >= topOffset - 2 else {
                    return
                }

                collapsedNativeBounceIsActive = false
                collapsedRecoveryAnchor = translation.height
                disableScrollPanIfNeeded(in: scrollView)
                setScrollOffset(topOffset, in: scrollView)
            }

            guard let collapsedRecoveryAnchor else { return }
            let effectiveTranslation = 沉浸封面拖动参数.展开阈值
                + translation.height
                - collapsedRecoveryAnchor
            currentCoverTranslation = effectiveTranslation
            _ = onChanged(
                CGSize(
                    width: translation.width,
                    height: effectiveTranslation
                )
            )

            let contentOffset: CGFloat

            let bounceStart = 沉浸封面拖动参数.展开阈值
                + 沉浸封面拖动参数.回弹交接余量
            if effectiveTranslation > bounceStart {
                contentOffset = 0
                reportBounceOffset(
                    rubberBandDistance(
                        effectiveTranslation - bounceStart,
                        dimension: scrollView.bounds.height
                    ),
                    settles: false
                )
            } else if effectiveTranslation
                >= -沉浸封面拖动参数.滚动交接余量 {
                contentOffset = 0
                reportBounceOffset(0, settles: false)
            } else {
                contentOffset = -effectiveTranslation
                    - 沉浸封面拖动参数.滚动交接余量
                reportBounceOffset(0, settles: false)
            }

            setScrollOffset(topOffset + contentOffset, in: scrollView)
        }

        private func setScrollOffset(
            _ verticalOffset: CGFloat,
            in scrollView: UIScrollView
        ) {
            guard scrollView.contentOffset.y != verticalOffset else { return }
            scrollView.setContentOffset(
                CGPoint(
                    x: scrollView.contentOffset.x,
                    y: verticalOffset
                ),
                animated: false
            )
        }

        private func reportBounceOffset(
            _ offset: CGFloat,
            settles: Bool
        ) {
            guard lastReportedBounceOffset != offset else { return }
            lastReportedBounceOffset = offset
            onBounceChanged(offset, settles)
        }

        private func rubberBandDistance(
            _ distance: CGFloat,
            dimension: CGFloat
        ) -> CGFloat {
            let dimension = max(dimension, 1)
            return (1 - 1 / (distance * 0.55 / dimension + 1))
                * dimension
        }

        private func settleScrollPosition(
            shouldExpand: Bool,
            in scrollView: UIScrollView
        ) {
            let topOffset = -scrollView.adjustedContentInset.top
            guard shouldExpand || scrollView.contentOffset.y < topOffset else {
                return
            }

            UIView.animate(
                withDuration: 0.34,
                delay: 0,
                usingSpringWithDamping: 0.86,
                initialSpringVelocity: 0,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                scrollView.contentOffset.y = topOffset
            }
        }

        private func disableScrollPanIfNeeded(in scrollView: UIScrollView) {
            guard !nativeScrollPanIsDisabled else { return }
            scrollView.panGestureRecognizer.isEnabled = false
            nativeScrollPanIsDisabled = true
        }

        private func stopNativeScrollAtTop(in scrollView: UIScrollView) {
            disableScrollPanIfNeeded(in: scrollView)
            scrollView.layer.removeAllAnimations()
            setScrollOffset(-scrollView.adjustedContentInset.top, in: scrollView)
        }

        private func restoreScrollPanIfNeeded() {
            guard nativeScrollPanIsDisabled else { return }
            scrollView?.panGestureRecognizer.isEnabled = true
            nativeScrollPanIsDisabled = false
        }

        private func resetGestureState() {
            gestureStartedExpanded = false
            coverOwnsGesture = false
            collapsedNativeBounceIsActive = false
            collapsedRecoveryAnchor = nil
            currentCoverTranslation = 0
            expansionFeedback = nil
        }

        private func enclosingScrollView(from view: UIView) -> UIScrollView? {
            var candidate = view.superview
            while let current = candidate {
                if let scrollView = current as? UIScrollView {
                    return scrollView
                }
                candidate = current.superview
            }
            return nil
        }
    }
}

enum 详情卡片样式 {
    static let 文本间距: CGFloat = 3
    static let 角色图片宽度: CGFloat = 112
    static let 角色图片高度: CGFloat = 146
}

/// 列表行里的元数据（日期、评分、进度等）一项接一项排列，放不下时整项换到下一行，
/// 不在一项中间断开：系统文字调到辅助功能的更大字体时，日期不会被拆成“2018-04-2”“7”两行。
struct 元数据流式布局: Layout {
    var 间距: CGFloat
    var 行距: CGFloat = 2
    var 对齐: HorizontalAlignment = .leading

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let 行们 = 排列(subviews, 宽度: proposal.width ?? .infinity)
        let 宽 = 行们.map(\.宽).max() ?? 0
        let 高 = 行们.map(\.高).reduce(0, +) + 行距 * CGFloat(max(行们.count - 1, 0))
        return CGSize(width: proposal.width.map { min($0, 宽) } ?? 宽, height: 高)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for 行 in 排列(subviews, 宽度: bounds.width) {
            var x: CGFloat = switch 对齐 {
            case .trailing: bounds.maxX - 行.宽
            case .center: bounds.minX + (bounds.width - 行.宽) / 2
            default: bounds.minX
            }
            for (下标, 尺寸) in 行.项 {
                subviews[下标].place(
                    at: CGPoint(x: x, y: y + (行.高 - 尺寸.height) / 2),
                    proposal: ProposedViewSize(width: min(尺寸.width, bounds.width), height: 尺寸.height)
                )
                x += 尺寸.width + 间距
            }
            y += 行.高 + 行距
        }
    }

    private struct 行 {
        var 项: [(Int, CGSize)] = []
        var 宽: CGFloat = 0
        var 高: CGFloat = 0
    }

    private func 排列(_ subviews: Subviews, 宽度: CGFloat) -> [行] {
        var 行们: [行] = []
        var 当前 = 行()
        for (下标, subview) in subviews.enumerated() {
            let 理想尺寸 = subview.sizeThatFits(.unspecified)
            let 尺寸 = 理想尺寸.width > 宽度
                ? subview.sizeThatFits(ProposedViewSize(width: 宽度, height: nil))
                : 理想尺寸
            guard 尺寸.width > 0 else { continue }
            let 新宽 = 当前.项.isEmpty ? 尺寸.width : 当前.宽 + 间距 + 尺寸.width
            if !当前.项.isEmpty, 新宽 > 宽度 {
                行们.append(当前)
                当前 = 行()
            }
            当前.宽 = 当前.项.isEmpty ? 尺寸.width : 当前.宽 + 间距 + 尺寸.width
            当前.高 = max(当前.高, 尺寸.height)
            当前.项.append((下标, 尺寸))
        }
        if !当前.项.isEmpty { 行们.append(当前) }
        return 行们
    }
}

enum 列表封面布局 {
    static let 宽度: CGFloat = 72
    static let 高度: CGFloat = 100

    /// 与所在列表单元格的圆角保持同一比例：iOS 26 起单元格圆角约 26pt，iOS 18 只有 10pt。
    static func 圆角(horizontalSizeClass: UserInterfaceSizeClass?) -> CGFloat {
        let 常规宽度iPad = UIDevice.current.userInterfaceIdiom == .pad
            && horizontalSizeClass == .regular
        if #available(iOS 26.0, *) {
            return 常规宽度iPad ? 10 : 16
        }
        return 常规宽度iPad ? 4 : 6
    }
}

enum 评论卡片布局 {
    static let 圆角: CGFloat = 28
    static let 内边距: CGFloat = 14
    static let 顶部内边距: CGFloat = 10
    static var 内层圆角: CGFloat { 圆角 - 内边距 }
    static let 间距: CGFloat = 12

    /// 详情页的评论预览：iPad 常规宽度排成两列
    @MainActor
    static func 使用双栏(_ sizeClass: UserInterfaceSizeClass?) -> Bool {
        UIDevice.current.userInterfaceIdiom == .pad && sizeClass == .regular
    }

    /// 两列时预览 4 条，正好排满两行
    static func 预览条数(双栏: Bool) -> Int {
        双栏 ? 4 : 3
    }
}

struct 沉浸详情等高双栏布局: Layout {
    var spacing: CGFloat = 16
    var divisionFrame: CGRect?
    var horizontalInset: CGFloat = 0

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard !subviews.isEmpty else { return .zero }

        let width = resolvedWidth(for: proposal, subviews: subviews)
        let placements = resolvedPlacements(
            totalWidth: width,
            columnCount: subviews.count
        )
        let height = zip(subviews, placements).reduce(CGFloat.zero) {
            currentHeight,
            pair in
            let (subview, placement) = pair
            let size = subview.sizeThatFits(
                ProposedViewSize(width: placement.width, height: nil)
            )
            return max(currentHeight, size.height)
        }

        return CGSize(width: width, height: height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard !subviews.isEmpty else { return }

        let placements = resolvedPlacements(
            totalWidth: bounds.width,
            columnCount: subviews.count
        )

        for (subview, placement) in zip(subviews, placements) {
            subview.place(
                at: CGPoint(
                    x: bounds.minX + placement.minX,
                    y: bounds.minY
                ),
                anchor: .topLeading,
                proposal: ProposedViewSize(
                    width: placement.width,
                    height: bounds.height
                )
            )
        }
    }

    private func resolvedWidth(
        for proposal: ProposedViewSize,
        subviews: Subviews
    ) -> CGFloat {
        if let proposedWidth = proposal.width {
            return max(proposedWidth, 0)
        }

        let idealWidths = subviews.map {
            $0.sizeThatFits(.unspecified).width
        }
        return idealWidths.reduce(0, +)
            + spacing * CGFloat(max(subviews.count - 1, 0))
    }

    private func resolvedPlacements(
        totalWidth: CGFloat,
        columnCount: Int
    ) -> [ColumnPlacement] {
        if let divisionPlacements = resolvedDivisionPlacements(
            totalWidth: totalWidth,
            columnCount: columnCount
        ) {
            return divisionPlacements
        }

        let totalSpacing = spacing * CGFloat(max(columnCount - 1, 0))
        let columnWidth = max(
            (totalWidth - totalSpacing) / CGFloat(columnCount),
            0
        )
        return (0..<columnCount).map { index in
            ColumnPlacement(
                minX: CGFloat(index) * (columnWidth + spacing),
                width: columnWidth
            )
        }
    }

    private func resolvedDivisionPlacements(
        totalWidth: CGFloat,
        columnCount: Int
    ) -> [ColumnPlacement]? {
        guard columnCount == 1 || columnCount == 2,
              let divisionFrame,
              divisionFrame.width.isFinite,
              divisionFrame.height.isFinite,
              divisionFrame.height > divisionFrame.width else {
            return nil
        }

        let divisionMinX = divisionFrame.minX - horizontalInset
        let divisionMaxX = divisionFrame.maxX - horizontalInset
        guard divisionMinX.isFinite,
              divisionMaxX.isFinite,
              divisionMinX > 0,
              divisionMaxX < totalWidth,
              divisionMaxX >= divisionMinX else {
            return nil
        }

        let leadingPlacement = ColumnPlacement(
            minX: 0,
            width: divisionMinX
        )
        let trailingPlacement = ColumnPlacement(
            minX: divisionMaxX,
            width: totalWidth - divisionMaxX
        )

        if columnCount == 1 {
            return [trailingPlacement]
        }
        return [leadingPlacement, trailingPlacement]
    }

    private struct ColumnPlacement {
        let minX: CGFloat
        let width: CGFloat
    }
}

private struct 液态玻璃Modifier<S: Shape>: ViewModifier {
    let glass: 平台玻璃
    let shape: S

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(沉浸详情外观.设置键)
    private var liquidGlassAppearance: 沉浸详情外观 = .clear

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), liquidGlassAppearance != .reduced {
            content.glassEffect(glass.glass, in: shape)
        } else {
            content
                .foregroundStyle(colorScheme == .dark ? Color.white : .black)
                .background {
                    shape.fill(.ultraThinMaterial)
                }
        }
    }
}

private struct 高透明材质按钮样式<S: Shape>: ButtonStyle {
    let shape: S
    let isProminent: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(colorScheme == .dark ? Color.white : .black)
            .padding(.horizontal, isProminent ? 14 : 10)
            .padding(.vertical, isProminent ? 10 : 8)
            .background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay {
                        if isProminent {
                            shape.fill(Color.accentColor.opacity(0.16))
                        }
                    }
            }
            .overlay {
                shape.stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
            }
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
    }
}

private struct 液态玻璃醒目按钮Modifier<S: Shape>: ViewModifier {
    let shape: S

    @AppStorage(沉浸详情外观.设置键)
    private var liquidGlassAppearance: 沉浸详情外观 = .clear

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), liquidGlassAppearance != .reduced {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(
                高透明材质按钮样式(shape: shape, isProminent: true)
            )
        }
    }
}

private struct 液态玻璃按钮Modifier<S: Shape>: ViewModifier {
    let shape: S

    @AppStorage(沉浸详情外观.设置键)
    private var liquidGlassAppearance: 沉浸详情外观 = .clear

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), liquidGlassAppearance != .reduced {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(
                高透明材质按钮样式(shape: shape, isProminent: false)
            )
        }
    }
}

/// 玻璃色调的编码 sRGB 分量。淡出时保留原色相，避免途经灰色。
private struct 沉浸玻璃色调分量: Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var opacity: Double

    init(red: Double, green: Double, blue: Double, opacity: Double) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }

    init(_ tint: 沉浸详情玻璃色调) {
        let value: Double = tint.明暗 == .white ? 1 : 0
        self.init(red: value, green: value, blue: value, opacity: tint.不透明度)
    }

    /// 仅用于无封面时的系统回退色调（黑或白），与外观环境无关，用默认环境解析即可。
    init(_ color: Color) {
        let resolved = color.resolve(in: EnvironmentValues())
        self.init(
            red: Double(resolved.red),
            green: Double(resolved.green),
            blue: Double(resolved.blue),
            opacity: Double(resolved.opacity)
        )
    }

    /// 透明目标沿用上一个色相，淡出时不经过灰色。
    static func 目标(_ target: Self?, keeping previous: Self?) -> Self {
        target ?? Self(
            red: previous?.red ?? 1,
            green: previous?.green ?? 1,
            blue: previous?.blue ?? 1,
            opacity: 0
        )
    }

    static func 目标(
        appearance: 沉浸详情外观,
        sample: 沉浸玻璃文字取样结果?,
        fallbackTint: Color?,
        colorScheme: ColorScheme,
        colorSchemeContrast: ColorSchemeContrast,
        是圣诞: Bool
    ) -> Self? {
        if 是圣诞 {
            let palette = 暖金冬夜配色(colorScheme: colorScheme, contrast: colorSchemeContrast)
            return palette.详情液态玻璃色调(
                appearance: appearance,
                sample: sample,
                fallbackTint: fallbackTint
            ).map { Self($0) }
        }
        guard appearance == .clear else { return nil }
        if let tint = sample?.glassTint { return Self(tint) }
        return fallbackTint.map { Self($0) }
    }

    var color: Color? {
        guard opacity > 0.002 else { return nil }
        return Color(
            Color.Resolved(
                colorSpace: .sRGB,
                red: Float(red),
                green: Float(green),
                blue: Float(blue),
                opacity: Float(opacity)
            )
        )
    }
}

private struct 沉浸玻璃色调插值视图<Output: View>: View, Animatable {
    var components: 沉浸玻璃色调分量
    let build: (Color?) -> Output

    var animatableData: AnimatablePair<
        AnimatablePair<Double, Double>,
        AnimatablePair<Double, Double>
    > {
        get {
            AnimatablePair(
                AnimatablePair(components.red, components.green),
                AnimatablePair(components.blue, components.opacity)
            )
        }
        set {
            components = 沉浸玻璃色调分量(
                red: newValue.first.first,
                green: newValue.first.second,
                blue: newValue.second.first,
                opacity: newValue.second.second
            )
        }
    }

    var body: some View {
        build(components.color)
    }
}

/// 让玻璃补偿色调平滑过渡。取样结果是在禁用动画的事务里写入的，
/// 所以这里自己记住当前色调，并在新的事务里做动画。
private struct 沉浸玻璃色调过渡<Output: View>: View {
    let target: 沉浸玻璃色调分量?
    let build: (Color?) -> Output

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: 沉浸玻璃色调分量?

    init(
        target: 沉浸玻璃色调分量?,
        @ViewBuilder build: @escaping (Color?) -> Output
    ) {
        self.target = target
        self.build = build
    }

    var body: some View {
        let targetComponents = 沉浸玻璃色调分量.目标(target, keeping: displayed)
        沉浸玻璃色调插值视图(
            components: displayed ?? targetComponents,
            build: build
        )
        .onAppear {
            displayed = targetComponents
        }
        .onChange(of: targetComponents) { _, newValue in
            let transaction = Transaction(
                animation: reduceMotion ? nil : .easeInOut(duration: 0.28)
            )
            withTransaction(transaction) {
                displayed = newValue
            }
        }
    }
}

private struct 沉浸详情玻璃Modifier<S: Shape>: ViewModifier {
    let appearance: 沉浸详情外观
    let sample: 沉浸玻璃文字取样结果?
    let fallbackTint: Color?
    let interactive: Bool
    let shape: S

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    private var 节日主题 = 节日主题中心.shared

    @ViewBuilder
    func body(content: Content) -> some View {
        let target = 沉浸玻璃色调分量.目标(
            appearance: appearance,
            sample: sample,
            fallbackTint: fallbackTint,
            colorScheme: colorScheme,
            colorSchemeContrast: colorSchemeContrast,
            是圣诞: 节日主题.当前.是圣诞
        )
        let glassContent = 沉浸玻璃色调过渡(target: target) { tint in
            content.modifier(
                液态玻璃Modifier(
                    glass: appearance.glass(tint: tint, interactive: interactive),
                    shape: shape
                )
            )
        }
        if appearance == .reduced, let sample {
            glassContent.environment(
                \.colorScheme,
                sample.usesDarkText ? .light : .dark
            )
        } else {
            glassContent
        }
    }
}

private struct 高透明提亮材质背景Modifier<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        content
            .background {
                shape
                    .fill(.ultraThinMaterial)
                    .opacity(0.48)
                    .overlay {
                        shape.fill(.white.opacity(0.08))
                    }
                    .allowsHitTesting(false)
            }
            .overlay {
                shape
                    .stroke(.white.opacity(0.2), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
    }
}

private struct 沉浸详情玻璃背景Modifier<S: Shape>: ViewModifier {
    let appearance: 沉浸详情外观
    let sample: 沉浸玻璃文字取样结果?
    let fallbackTint: Color?
    let usesBrightReducedMaterial: Bool
    let shape: S

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    private var 节日主题 = 节日主题中心.shared

    @ViewBuilder
    func body(content: Content) -> some View {
        if appearance == .reduced && usesBrightReducedMaterial {
            content.高透明提亮材质背景(in: shape)
        } else {
            let target = 沉浸玻璃色调分量.目标(
                appearance: appearance,
                sample: sample,
                fallbackTint: fallbackTint,
                colorScheme: colorScheme,
                colorSchemeContrast: colorSchemeContrast,
                是圣诞: 节日主题.当前.是圣诞
            )
            content
                .background {
                    let glassShape = 沉浸玻璃色调过渡(target: target) { tint in
                        shape
                            .fill(.clear)
                            .modifier(
                                液态玻璃Modifier(
                                    glass: appearance.glass(tint: tint),
                                    shape: shape
                                )
                            )
                    }
                    .allowsHitTesting(false)
                    if appearance == .reduced, let sample {
                        glassShape.environment(
                            \.colorScheme,
                            sample.usesDarkText ? .light : .dark
                        )
                    } else {
                        glassShape
                    }
                }
        }
    }
}

private struct 沉浸详情解析文字颜色Modifier: AnimatableModifier {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat
    var opacity: CGFloat

    var animatableData: AnimatablePair<
        AnimatablePair<CGFloat, CGFloat>,
        AnimatablePair<CGFloat, CGFloat>
    > {
        get {
            AnimatablePair(
                AnimatablePair(red, green),
                AnimatablePair(blue, opacity)
            )
        }
        set {
            red = newValue.first.first
            green = newValue.first.second
            blue = newValue.second.first
            opacity = newValue.second.second
        }
    }

    func body(content: Content) -> some View {
        content.foregroundStyle(
            Color(
                red: Double(red),
                green: Double(green),
                blue: Double(blue),
                opacity: Double(opacity)
            )
        )
    }
}

private struct 沉浸详情文字颜色过渡Modifier: ViewModifier {
    let color: Color
    let animationKey: Int

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @Environment(\.colorScheme)
    private var colorScheme
    @Environment(\.colorSchemeContrast)
    private var colorSchemeContrast

    private static let lightNormalTraits = UITraitCollection(mutations: {
        $0.userInterfaceStyle = .light
        $0.accessibilityContrast = .normal
    })
    private static let lightHighTraits = UITraitCollection(mutations: {
        $0.userInterfaceStyle = .light
        $0.accessibilityContrast = .high
    })
    private static let darkNormalTraits = UITraitCollection(mutations: {
        $0.userInterfaceStyle = .dark
        $0.accessibilityContrast = .normal
    })
    private static let darkHighTraits = UITraitCollection(mutations: {
        $0.userInterfaceStyle = .dark
        $0.accessibilityContrast = .high
    })

    func body(content: Content) -> some View {
        let traits: UITraitCollection = switch (colorScheme, colorSchemeContrast) {
        case (.dark, .increased): Self.darkHighTraits
        case (.dark, _): Self.darkNormalTraits
        case (_, .increased): Self.lightHighTraits
        default: Self.lightNormalTraits
        }
        let uiColor = UIColor(color).resolvedColor(with: traits)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if !uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            var w: CGFloat = 0
            if uiColor.getWhite(&w, alpha: &a) {
                r = w; g = w; b = w
            } else {
                a = 1
            }
        }
        return content
            .modifier(
                沉浸详情解析文字颜色Modifier(
                    red: r,
                    green: g,
                    blue: b,
                    opacity: a
                )
            )
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 0.28),
                value: animationKey
            )
            .modifier(沉浸取样校准隐藏Modifier())
    }
}

extension View {
    func 高透明提亮材质背景<S: Shape>(in shape: S) -> some View {
        modifier(高透明提亮材质背景Modifier(shape: shape))
    }

    func 液态玻璃<S: Shape>(_ glass: 平台玻璃, in shape: S) -> some View {
        modifier(液态玻璃Modifier(glass: glass, shape: shape))
    }

    func 液态玻璃醒目按钮<S: Shape>(in shape: S) -> some View {
        modifier(液态玻璃醒目按钮Modifier(shape: shape))
    }

    func 液态玻璃按钮<S: Shape>(in shape: S) -> some View {
        modifier(液态玻璃按钮Modifier(shape: shape))
    }

    func 沉浸详情文字前景色(
        _ color: Color,
        style: 沉浸详情文字样式
    ) -> some View {
        modifier(
            沉浸详情文字颜色过渡Modifier(
                color: color,
                animationKey: style.colorAnimationKey
            )
        )
    }

    func 沉浸详情玻璃<S: Shape>(
        _ appearance: 沉浸详情外观,
        sample: 沉浸玻璃文字取样结果? = nil,
        fallbackTint: Color? = nil,
        interactive: Bool = false,
        in shape: S
    ) -> some View {
        modifier(
            沉浸详情玻璃Modifier(
                appearance: appearance,
                sample: sample,
                fallbackTint: fallbackTint,
                interactive: interactive,
                shape: shape
            )
        )
    }

    func 沉浸详情文字阴影(
        _ style: 沉浸详情文字样式
    ) -> some View {
        shadow(
            color: style.contrastShadowColor,
            radius: style.contrastShadowRadius,
            y: style.contrastShadowYOffset
        )
        .modifier(沉浸取样校准隐藏Modifier())
    }

    func 沉浸详情玻璃背景<S: Shape>(
        _ appearance: 沉浸详情外观,
        sample: 沉浸玻璃文字取样结果? = nil,
        fallbackTint: Color? = nil,
        usesBrightReducedMaterial: Bool = false,
        in shape: S
    ) -> some View {
        modifier(
            沉浸详情玻璃背景Modifier(
                appearance: appearance,
                sample: sample,
                fallbackTint: fallbackTint,
                usesBrightReducedMaterial: usesBrightReducedMaterial,
                shape: shape
            )
        )
    }

    /// 用 `Animatable` 逐帧驱动高度，使 Liquid Glass 背景在内容高度变化时平滑伸缩而不跳动；
    /// 宽度变化（旋转、分屏、侧栏伸缩）或首次测量时直接跟随，不做动画。
    func 沉浸卡片平滑高度(duration: Double = 0.25) -> some View {
        modifier(沉浸卡片平滑高度Modifier(duration: duration))
    }
}

private struct 可动画高度Modifier: ViewModifier, Animatable {
    var height: CGFloat
    let isEnabled: Bool

    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content.frame(
            height: isEnabled ? max(height, 0) : nil,
            alignment: .topLeading
        )
    }
}

private struct 沉浸卡片平滑高度Modifier: ViewModifier {
    let duration: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayedHeight: CGFloat = 0
    @State private var hasMeasuredHeight = false
    @State private var lastMeasuredWidth: CGFloat?

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                guard newSize.width.isFinite,
                      newSize.height.isFinite,
                      newSize.width > 0,
                      newSize.height > 0 else {
                    return
                }
                let widthChanged = lastMeasuredWidth.map {
                    abs($0 - newSize.width) > 0.5
                } ?? true
                let heightChanged = abs(displayedHeight - newSize.height) >= 0.5
                lastMeasuredWidth = newSize.width

                guard hasMeasuredHeight, !widthChanged, heightChanged, !reduceMotion else {
                    var transaction = Transaction()
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        displayedHeight = newSize.height
                        hasMeasuredHeight = true
                    }
                    return
                }

                var transaction = Transaction(animation: .easeOut(duration: duration))
                transaction.disablesAnimations = false
                withTransaction(transaction) {
                    displayedHeight = newSize.height
                }
            }
            .modifier(
                可动画高度Modifier(
                    height: displayedHeight,
                    isEnabled: hasMeasuredHeight
                )
            )
            .clipped()
    }
}

struct 详情更多入口按钮样式: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(
                configuration.isPressed && !reduceMotion ? 0.96 : 1
            )
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.12),
                value: configuration.isPressed
            )
    }
}

struct 模糊解除提示: View {
    let isPresented: Bool

    var body: some View {
        if isPresented {
            Label(prompt, systemImage: "hand.tap")
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .液态玻璃(.regular, in: Capsule())
                .transition(.opacity)
                .accessibilityAddTraits(.isStaticText)
        }
    }

    private var prompt: LocalizedStringKey {
        "再次轻点以解除模糊"
    }
}

#if DEBUG
#Preview("沉浸详情：玻璃色调过渡") {
    // 封面取样结果变化时，玻璃的补偿色调平滑过渡；“无色调”时淡出而不经过灰色
    @Previewable @State var 色调: Color? = Color(red: 0.32, green: 0.52, blue: 0.30).opacity(0.35)
    let 选项: [(String, Color?)] = [
        ("森林", Color(red: 0.32, green: 0.52, blue: 0.30).opacity(0.35)),
        ("夜空", Color(red: 0.12, green: 0.16, blue: 0.38).opacity(0.45)),
        ("夕阳", Color(red: 0.86, green: 0.48, blue: 0.30).opacity(0.35)),
        ("无色调", nil),
    ]
    ZStack {
        CachedAsyncImage(url: URL(string: 预览数据.芙莉莲.封面), contentMode: .fill)
            .ignoresSafeArea()
        VStack(spacing: 24) {
            沉浸玻璃色调过渡(target: 色调.map(沉浸玻璃色调分量.init)) { tint in
                Text(verbatim: "葬送のフリーレン")
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .modifier(液态玻璃Modifier(
                        glass: 沉浸详情外观.clear.glass(tint: tint),
                        shape: RoundedRectangle(cornerRadius: 28, style: .continuous)
                    ))
            }
            .padding(.horizontal, 20)
            HStack {
                ForEach(选项.indices, id: \.self) { index in
                    Button(选项[index].0) {
                        色调 = 选项[index].1
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}
#endif
