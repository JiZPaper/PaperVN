import Combine
import Foundation
import SwiftUI
import UIKit

// VNDB作品、发行版本列表共用的图片、加载状态、占位行与分页视图模型（原探索页面留下的组件）。

enum 探索发行版本沉浸取样框PreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] { [:] }

    static func reduce(
        value: inout [String: CGRect],
        nextValue: () -> [String: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

extension View {
    func 发行版本沉浸取样框(_ keys: [String]) -> some View {
        background {
            GeometryReader { proxy in
                let frame = proxy.frame(in: .named("ReleaseImmersiveDetailSampling"))
                if 探索发行版本沉浸取样框有效(frame) {
                    Color.clear.preference(
                        key: 探索发行版本沉浸取样框PreferenceKey.self,
                        value: Dictionary(uniqueKeysWithValues: keys.map { ($0, frame) })
                    )
                } else {
                    Color.clear
                }
            }
        }
        .沉浸取样校准登记("发行版本", keys: keys)
    }

    @ViewBuilder
    func 发行版本沉浸取样框(_ frames: [String: CGRect]) -> some View {
        if frames.values.allSatisfy(探索发行版本沉浸取样框有效) {
            preference(
                key: 探索发行版本沉浸取样框PreferenceKey.self,
                value: frames
            )
        } else {
            self
        }
    }
}

func 探索发行版本沉浸取样框有效(_ frame: CGRect) -> Bool {
    frame.minX.isFinite
        && frame.minY.isFinite
        && frame.width.isFinite
        && frame.height.isFinite
        && frame.width > 0
        && frame.height > 0
}

extension View {
    @ViewBuilder
    func 探索列表样式(隐藏背景: Bool = false) -> some View {
        if 隐藏背景 {
            平台分组列表样式()
                .scrollContentBackground(.hidden)
        } else {
            平台分组列表样式()
                .scrollContentBackground(.visible)
        }
    }

}

struct 探索详情液态玻璃背景Modifier: ViewModifier {
    let appearance: 沉浸详情外观
    let hasImage: Bool
    let fallbackTint: Color?
    let backgroundColor: Color

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    private var 节日主题 = 节日主题中心.shared

    func body(content: Content) -> some View {
        let tint: Color? = if 节日主题.当前.是圣诞 {
            暖金冬夜配色(colorScheme: colorScheme, contrast: colorSchemeContrast)
                .详情全屏玻璃背景色调(
                    appearance: appearance,
                    hasImage: hasImage,
                    fallbackTint: fallbackTint
                )
        } else {
            appearance == .clear && !hasImage ? fallbackTint : nil
        }

        content
            .scrollContentBackground(.hidden)
            .background(backgroundColor.ignoresSafeArea())
            .background {
                Rectangle()
                    .fill(.clear)
                    .液态玻璃(
                        appearance.glass(tint: tint),
                        in: Rectangle()
                    )
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func 探索详情液态玻璃背景(
        _ appearance: 沉浸详情外观,
        hasImage: Bool = false,
        fallbackTint: Color?,
        backgroundColor: Color = .平台系统背景
    ) -> some View {
        modifier(
            探索详情液态玻璃背景Modifier(
                appearance: appearance,
                hasImage: hasImage,
                fallbackTint: fallbackTint,
                backgroundColor: backgroundColor
            )
        )
    }
}

struct 探索安全图片: View {
    let id: String
    let url: String?
    let sexual: Double?
    let violence: Double?
    let width: CGFloat
    let height: CGFloat
    let confirmation: 模糊解除确认器
    var cornerRadius: CGFloat = 22
    var showsBorder = true
    var allowsReveal = false

    @State private var isRevealed = false

    @AppStorage(App设置键.contentFilterEnabled)
    private var contentFilterEnabled = false
    @AppStorage(App设置键.sexualThreshold)
    private var sexualThreshold: Double = 0.8
    @AppStorage(App设置键.violenceThreshold)
    private var violenceThreshold: Double = 1
    @AppStorage(App设置键.filterMode)
    private var filterMode: 内容过滤模式 = .both
    @AppStorage(App设置键.contentRestrictionMethod)
    private var contentRestrictionMethod: 内容限制方式 = .blurred

    private var isRestricted: Bool {
        shouldRestrict && (
            contentRestrictionMethod == .hidden || !isRevealed
        )
    }

    var body: some View {
        ZStack {
            CachedAsyncImage(
                url: URL(string: url ?? ""),
                contentMode: .fill,
                targetMaxPixelSize: ceil(max(width, height) * 3)
            )
                .frame(width: width, height: height)
                .clipped()
                .应用不安全内容限制(
                    isRestricted,
                    method: contentRestrictionMethod,
                    blurRadius: 16
                )

            if url == nil || URL(string: url ?? "") == nil {
                Image(systemName: "photo")
                    .font(.title2)
                    .foregroundStyle(.tertiary)
            }

            if isRestricted,
               contentRestrictionMethod == .blurred,
               allowsReveal,
               canRevealRestriction {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        confirmation.request(id: id) {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                isRevealed = true
                            }
                        }
                    }
                    .accessibilityLabel("连按两次以解除模糊")
            }
        }
        .frame(width: width, height: height)
        .background(Color.secondary.opacity(0.1))
        .clipShape(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
        .overlay {
            if showsBorder {
                RoundedRectangle(
                    cornerRadius: cornerRadius,
                    style: .continuous
                )
                .stroke(Color.secondary.opacity(0.12), lineWidth: 0.5)
            }
        }
        .accessibilityHidden(url == nil)
    }

    private var shouldRestrict: Bool {
        内容安全限制判定.图片需要限制(
            sexual: sexual,
            violence: violence,
            enabled: contentFilterEnabled,
            sexualThreshold: sexualThreshold,
            violenceThreshold: violenceThreshold,
            mode: filterMode
        )
    }

    private var canRevealRestriction: Bool {
        内容安全限制判定.图片允许手动解除模糊(
            sexual: sexual,
            enabled: contentFilterEnabled,
            sexualThreshold: sexualThreshold,
            mode: filterMode
        )
    }
}

struct 探索元数据: View {
    let systemImage: String
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
                .font(.caption2)
            Text(verbatim: text)
                .lineLimit(1)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}

struct 探索发行版本行: View {
    let item: 探索发行版本
    let confirmation: 模糊解除确认器
    var verticalAlignment: VerticalAlignment = .top

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @AppStorage(App设置键.staffNameLang)
    private var staffNameLang: 制作人员语言 = .romaji

    private var cover: 探索发行图片? {
        item.images?.first {
            $0.url != nil || $0.thumbnail != nil
        }
    }

    var body: some View {
        HStack(alignment: verticalAlignment, spacing: 12) {
            探索安全图片(
                id: "release-\(item.id)",
                url: cover?.url
                    ?? cover?.thumbnail
                    ?? item.visualNovels?.first?.image?.url
                    ?? item.visualNovels?.first?.image?.thumbnail,
                sexual: cover?.sexual ?? item.visualNovels?.first?.image?.sexual,
                violence: cover?.violence ?? item.visualNovels?.first?.image?.violence,
                width: 72,
                height: 100,
                confirmation: confirmation,
                cornerRadius: coverCornerRadius
            )

            VStack(alignment: .leading, spacing: 列表行布局.主副标题间距) {
                多语言列表文本(
                    文本: displayedTitle,
                    isJapanese: staffNameLang == .original,
                    层级: .主标题,
                    语言来源已知: false,
                    空格视为日语: true
                )
                    .lineLimit(2)

                if let alternateTitle {
                    多语言列表文本(
                        文本: alternateTitle,
                        isJapanese: staffNameLang != .original,
                        层级: .副标题,
                        语言来源已知: false,
                        空格视为日语: true
                    )
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    if let released = item.released {
                        探索元数据(systemImage: "calendar", text: released)
                    }
                    if item.freeware == true {
                        探索元数据(systemImage: "gift", text: String(localized: "免费"))
                    }
                    if item.official == true {
                        探索元数据(systemImage: "checkmark.seal", text: String(localized: "官方"))
                    }
                }

                let languages = ListFormatter.localizedString(byJoining:
                    (item.languages ?? []).prefix(3).map {
                        VNDB显示工具.语言名称($0.lang)
                    }
                )
                let platforms = ListFormatter.localizedString(byJoining:
                    (item.platforms ?? []).prefix(2).map {
                        VNDB显示工具.平台名称($0)
                    }
                )
                let availability = [languages, platforms]
                    .filter { !$0.isEmpty }
                    .joined(separator: "·")
                if !availability.isEmpty {
                    Text(verbatim: availability)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var coverCornerRadius: CGFloat {
        列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass)
    }

    private var displayedTitle: String {
        人物名称工具.显示名称(
            name: item.title,
            original: item.alttitle,
            偏好: staffNameLang
        )
    }

    private var alternateTitle: String? {
        人物名称工具.备用名称(
            name: item.title,
            original: item.alttitle,
            偏好: staffNameLang
        )
    }
}

func 探索人物名称富文本(
    _ text: String,
    language: 制作人员语言,
    size: CGFloat
) -> AttributedString {
    标题工具.生成富文本(
        文本: text,
        isJapanese: language == .original,
        基础大小: size,
        日文字体名称: "HiraginoSans-W4",
        语言来源已知: false,
        空格视为日语: true
    )
}

func 探索占位线(
    width: CGFloat,
    height: CGFloat,
    opacity: Double = 0.1
) -> some View {
    RoundedRectangle(cornerRadius: height / 2, style: .continuous)
        .fill(Color.secondary.opacity(opacity))
        .frame(width: width, height: height)
}

struct 探索加载中标题: View {
    var body: some View {
        HStack(spacing: 8) {
            平台持续加载指示器()
            Text("正在加载…")
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }
}

struct 探索视觉小说加载占位行: View {
    let index: Int
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var coverCornerRadius: CGFloat {
        列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: coverCornerRadius, style: .continuous)
                .fill(Color.secondary.opacity(0.14))
                .frame(width: 72, height: 100)

            VStack(alignment: .leading, spacing: 列表行布局.主副标题间距) {
                探索占位线(width: index.isMultiple(of: 2) ? 188 : 158, height: 16, opacity: 0.14)
                探索占位线(width: 132, height: 12)
                探索占位线(width: 156, height: 10, opacity: 0.08)
                探索占位线(width: 122, height: 10, opacity: 0.08)
                探索占位线(width: 168, height: 10, opacity: 0.06)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct 探索发行版本加载占位行: View {
    let index: Int
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: coverCornerRadius, style: .continuous)
                .fill(Color.secondary.opacity(0.14))
                .frame(width: 72, height: 100)

            VStack(alignment: .leading, spacing: 列表行布局.主副标题间距) {
                探索占位线(width: index.isMultiple(of: 2) ? 188 : 164, height: 16, opacity: 0.14)
                探索占位线(width: 132, height: 12, opacity: 0.1)
                探索占位线(width: 116, height: 10, opacity: 0.08)
                探索占位线(width: 150, height: 10, opacity: 0.08)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var coverCornerRadius: CGFloat {
        列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass)
    }
}

struct 探索加载失败提示: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(verbatim: message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            if let retry {
                探索重试按钮(action: retry)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct 探索重试按钮: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("重试")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(minWidth: 88, minHeight: 44)
                .background(Color.blue, in: Capsule())
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
        .accessibilityLabel("重试")
    }
}

struct 探索加载失败页面: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        平台内容不可用视图 {
            Label("无法加载", systemImage: "wifi.exclamationmark")
        } description: {
            Text(verbatim: message)
        } actions: {
            探索重试按钮(action: retry)
        }
    }
}
