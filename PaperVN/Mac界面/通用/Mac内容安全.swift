import SwiftUI

/// 读取内容安全设置。键与默认值和 iOS 相同（设置.swift）。
@propertyWrapper
struct Mac内容安全设置读取: DynamicProperty {
    @AppStorage(App设置键.contentFilterEnabled) private var enabled = false
    @AppStorage(App设置键.sexualThreshold) private var sexualThreshold: Double = 0.8
    @AppStorage(App设置键.violenceThreshold) private var violenceThreshold: Double = 1
    @AppStorage(App设置键.filterMode) private var mode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod) private var method: 内容限制方式 = .blurred

    struct 设置 {
        let enabled: Bool
        let sexualThreshold: Double
        let violenceThreshold: Double
        let mode: 内容过滤模式
        let method: 内容限制方式

        func 图片需要限制(sexual: Double?, violence: Double?) -> Bool {
            内容安全限制判定.图片需要限制(
                sexual: sexual, violence: violence, enabled: enabled,
                sexualThreshold: sexualThreshold, violenceThreshold: violenceThreshold, mode: mode
            )
        }

        func 视觉小说截屏需要限制(sexual: Double?, violence: Double?) -> Bool {
            内容安全限制判定.视觉小说截屏需要限制(
                sexual: sexual, violence: violence, enabled: enabled,
                sexualThreshold: sexualThreshold, violenceThreshold: violenceThreshold, mode: mode
            )
        }

        func 允许手动解除(sexual: Double?) -> Bool {
            内容安全限制判定.图片允许手动解除模糊(
                sexual: sexual, enabled: enabled, sexualThreshold: sexualThreshold, mode: mode
            )
        }

        func 视觉小说需要限制(_ item: 视觉小说搜索结果) -> Bool {
            内容安全限制判定.视觉小说需要限制(
                item, enabled: enabled, sexualThreshold: sexualThreshold,
                violenceThreshold: violenceThreshold, mode: mode
            )
        }

        func 色情标签需要限制(_ isAdult: Bool) -> Bool {
            内容安全限制判定.色情标签需要限制(isAdult, enabled: enabled, mode: mode)
        }

        func 色情特征需要限制(_ isSexual: Bool?) -> Bool {
            内容安全限制判定.色情特征需要限制(isSexual, enabled: enabled, mode: mode)
        }
    }

    var wrappedValue: 设置 {
        设置(enabled: enabled, sexualThreshold: sexualThreshold, violenceThreshold: violenceThreshold, mode: mode, method: method)
    }
}

/// 按内容安全设置模糊或隐藏的网络图片。和 iOS 一样：
/// - 限制方式为“隐藏”时不显示图片；
/// - 为“模糊”时，允许手动解除的图片要连续点按两次才显示（第一次点按出现提示），每张单独解除；
/// - 露骨图片始终受限制，只有在 PaperVN 网站开启敏感内容后才能逐张点按显示。
struct Mac安全图片: View {
    let url: URL?
    let sexual: Double?
    let violence: Double?
    var contentMode: ContentMode = .fill
    /// 列表里的小封面不能点按解除（点按是打开作品）。
    var 允许解除 = false
    /// 把“作品本身带成人标签”之类的额外条件算进来。
    var 额外限制 = false
    /// 详情页截屏在用户关闭安全限制后不再模糊。
    var 按视觉小说截屏规则 = false
    /// 非空时按像素上限下采样，降低列表/书架缩略图内存与解码耗时。
    var 最大像素边长: CGFloat? = nil

    @Mac内容安全设置读取 private var 安全
    @State private var 已解除 = false
    @State private var 等待确认 = false
    @State private var 确认任务: Task<Void, Never>?

    init(_ url: URL?, sexual: Double?, violence: Double?, contentMode: ContentMode = .fill, 允许解除: Bool = false, 额外限制: Bool = false, 按视觉小说截屏规则: Bool = false, 最大像素边长: CGFloat? = nil) {
        self.url = url
        self.sexual = sexual
        self.violence = violence
        self.contentMode = contentMode
        self.允许解除 = 允许解除
        self.额外限制 = 额外限制
        self.按视觉小说截屏规则 = 按视觉小说截屏规则
        self.最大像素边长 = 最大像素边长
    }

    init(_ string: String?, sexual: Double?, violence: Double?, contentMode: ContentMode = .fill, 允许解除: Bool = false, 额外限制: Bool = false, 按视觉小说截屏规则: Bool = false, 最大像素边长: CGFloat? = nil) {
        self.init(string.flatMap(URL.init(string:)), sexual: sexual, violence: violence, contentMode: contentMode, 允许解除: 允许解除, 额外限制: 额外限制, 按视觉小说截屏规则: 按视觉小说截屏规则, 最大像素边长: 最大像素边长)
    }

    private var 需要限制: Bool {
        额外限制 || (按视觉小说截屏规则
            ? 安全.视觉小说截屏需要限制(sexual: sexual, violence: violence)
            : 安全.图片需要限制(sexual: sexual, violence: violence))
    }

    private var 正在限制: Bool {
        需要限制 && (安全.method == .hidden || !已解除)
    }

    private var 可以解除: Bool {
        允许解除 && 安全.method == .blurred && 安全.允许手动解除(sexual: sexual)
            && 家长控制中心.shared.canRevealRestrictedContent
    }

    var body: some View {
        ZStack {
            if 正在限制 && 安全.method == .hidden {
                Rectangle().fill(.quaternary.opacity(0.6))
                Image(systemName: "eye.slash")
                    .font(.title3)
                    .foregroundStyle(.tertiary)
            } else {
                Mac网络图片(url, contentMode: contentMode, 最大像素边长: 最大像素边长)
                    .blur(radius: 正在限制 ? 18 : 0, opaque: true)
                    .clipped()
            }
            if 正在限制, 可以解除 {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { 请求解除() }
                    .accessibilityLabel("连按两次以解除模糊")
                if 等待确认 {
                    Label("再次点按以解除模糊", systemImage: "hand.tap")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .glassEffect(.regular, in: Capsule())
                        .transition(.opacity)
                }
            }
        }
        .onChange(of: url) { _, _ in 已解除 = false }
        .onDisappear { 确认任务?.cancel() }
    }

    private func 请求解除() {
        if 等待确认 {
            确认任务?.cancel()
            withAnimation(.easeInOut(duration: 0.2)) {
                等待确认 = false
                已解除 = true
            }
            return
        }
        withAnimation(.easeInOut(duration: 0.18)) { 等待确认 = true }
        确认任务?.cancel()
        确认任务 = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.18)) { 等待确认 = false }
        }
    }
}
