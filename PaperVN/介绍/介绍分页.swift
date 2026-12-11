import SwiftUI

/// 首次介绍和版本介绍共用的翻页、返回和完成操作。
struct 介绍分页<Page: Hashable, Content: View>: View {
    let 页面: [Page]
    @Binding var 序号: Int
    let onFinish: () -> Void
    @ViewBuilder let content: (Page) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var 向后翻页 = true

    private var 是最后一页: Bool { 序号 == 页面.count - 1 }

    var body: some View {
        NavigationStack {
            分页内容
            .介绍柔和底边()
            .介绍底栏 {
                VStack(spacing: 14) {
                    页数指示
                    继续按钮
                        .frame(maxWidth: 320)
                }
                .padding(.horizontal, 28)
                .padding(.top, 20)
                .padding(.bottom, 8)
            }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            // 第一页没有返回按钮，导航栏也要保持显示，否则文字会比其他页面高
            .toolbarVisibility(.visible, for: .navigationBar)
            #endif
            .toolbar {
                if 序号 > 0 {
                    ToolbarItem(placement: .navigation) {
                        Button {
                            翻页(到: 序号 - 1)
                        } label: {
                            Label("上一页", systemImage: "chevron.backward")
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private var 分页内容: some View {
        ZStack {
            content(页面[序号])
                .id(页面[序号])
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .move(edge: 向后翻页 ? .trailing : .leading),
                            removal: .move(edge: 向后翻页 ? .leading : .trailing)
                        )
                )
        }
    }

    /// 与系统的页面指示器一样：当前页是一个拉长的胶囊，其余是小圆点。
    private var 页数指示: some View {
        HStack(spacing: 8) {
            ForEach(页面.indices, id: \.self) { 位置 in
                Capsule()
                    .fill(位置 == 序号 ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: 位置 == 序号 ? 20 : 8, height: 8)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: 序号)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("第\(序号 + 1)页，共\(页面.count)页"))
    }

    private var 继续按钮: some View {
        Button {
            if 是最后一页 {
                onFinish()
            } else {
                翻页(到: 序号 + 1)
            }
        } label: {
            Text(是最后一页 ? "开始使用PaperVN" : "继续")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .介绍醒目按钮样式()
    }

    /// 先更新方向，下一帧再换页：被移除的页面会沿用它上一次渲染时的转场，
    /// 方向和换页放在同一次更新里，返回时旧页面会往错误的方向滑出。
    private func 翻页(到 目标: Int) {
        guard 页面.indices.contains(目标), 目标 != 序号 else { return }
        向后翻页 = 目标 > 序号
        Task { @MainActor in
            withAnimation(.smooth(duration: 0.4)) {
                序号 = 目标
            }
        }
    }
}

struct 介绍单页<Content: View>: View {
    var 栏目: LocalizedStringKey? = nil
    let 标题: LocalizedStringKey
    var 副标题: LocalizedStringKey? = nil
    let 说明: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    if let 栏目 {
                        Text(栏目)
                            .font(.headline)
                            .foregroundStyle(.tint)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(标题)
                            .foregroundStyle(.primary)
                        if let 副标题 {
                            Text(副标题)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.largeTitle.bold())
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)

                Text(说明)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                content
                    .padding(.top, 8)
            }
            .padding(.horizontal, 28)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .介绍底部淡出()
    }
}

extension View {
    /// 内容从页数指示上方开始渐渐淡出，在底栏（页数指示、继续按钮、主屏幕指示器）下面持续变淡直到屏幕底部，
    /// 不会中途突然断开；页数指示处只剩淡淡的内容，不影响辨认。底部安全区域已包含底栏高度
    func 介绍底部淡出() -> some View {
        mask {
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black.opacity(0.2), location: 0.25),
                            .init(color: .black.opacity(0.06), location: 0.55),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: proxy.safeAreaInsets.bottom + 24)
                }
                .ignoresSafeArea()
            }
        }
    }

    /// iOS 26 起的底栏、柔和滚动边缘和液态玻璃按钮；iOS 18 退回系统原有的写法。
    @ViewBuilder
    fileprivate func 介绍底栏<栏: View>(@ViewBuilder content: () -> 栏) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .bottom, content: content)
        } else {
            safeAreaInset(edge: .bottom, content: content)
        }
        #else
        safeAreaBar(edge: .bottom, content: content)
        #endif
    }

    @ViewBuilder
    fileprivate func 介绍柔和底边() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            self
        }
        #else
        scrollEdgeEffectStyle(.soft, for: .bottom)
        #endif
    }

    @ViewBuilder
    func 介绍醒目按钮样式() -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
        #else
        buttonStyle(.glassProminent)
        #endif
    }
}
