import SwiftUI

enum 沉浸详情布局 {
    static let 主要信息间距: CGFloat = 14
    static let 媒体卡片宽度: CGFloat = 142
    static let 媒体卡片高度: CGFloat = 190
    static let 背景扩展透明缓冲: CGFloat = 256
    static let 紧凑内联标签上限 = 14
    static let 常规内联标签上限 = 28
}

/// 与 `Glass` 同形的描述值，iOS 26 以下也能构造；仅在 iOS 26 及以上按原调用顺序转成 `Glass`。
struct 平台玻璃 {
    private enum 基础 {
        case regular
        case clear
    }

    private enum 调整 {
        case tint(Color?)
        case interactive(Bool)
    }

    private let base: 基础
    private let adjustments: [调整]

    static var regular: Self {
        Self(base: .regular, adjustments: [])
    }

    static var clear: Self {
        Self(base: .clear, adjustments: [])
    }

    func tint(_ color: Color?) -> Self {
        Self(base: base, adjustments: adjustments + [.tint(color)])
    }

    func interactive(_ isEnabled: Bool = true) -> Self {
        Self(base: base, adjustments: adjustments + [.interactive(isEnabled)])
    }

    @available(iOS 26.0, *)
    var glass: Glass {
        var glass: Glass = switch base {
        case .regular: .regular
        case .clear: .clear
        }
        for adjustment in adjustments {
            switch adjustment {
            case let .tint(color):
                glass = glass.tint(color)
            case let .interactive(isEnabled):
                glass = glass.interactive(isEnabled)
            }
        }
        return glass
    }
}

struct 沉浸详情文字样式 {
    let appearance: 沉浸详情外观
    let sample: 沉浸玻璃文字取样结果?
    let fallbackColorScheme: ColorScheme

    private var usesAdaptiveColors: Bool {
        (appearance == .clear || appearance == .reduced) && sample != nil
    }

    private var usesDarkText: Bool? {
        sample?.usesDarkText
    }

    var usesWhiteText: Bool {
        usesAdaptiveColors && usesDarkText == false
    }

    var colorAnimationKey: Int {
        guard usesAdaptiveColors else { return 0 }
        return usesDarkText == true ? 1 : 2
    }

    var primary: Color {
        guard usesAdaptiveColors else { return .primary }
        return usesDarkText == true ? .black : .white
    }

    var secondary: Color {
        guard usesAdaptiveColors else { return .secondary }
        return primary.opacity(usesWhiteText ? 0.92 : 0.78)
    }

    var tertiary: Color {
        guard usesAdaptiveColors else { return .secondary.opacity(0.7) }
        return primary.opacity(usesWhiteText ? 0.86 : 0.7)
    }

    var capsule: Color {
        guard usesAdaptiveColors else { return .secondary }
        return primary.opacity(usesWhiteText ? 0.78 : 0.62)
    }

    var colorScheme: ColorScheme {
        guard usesAdaptiveColors else { return fallbackColorScheme }
        return usesDarkText == true ? .light : .dark
    }

    var contrastShadowColor: Color {
        guard usesAdaptiveColors,
              sample?.needsContrastShadow == true else {
            return .clear
        }
        // 阴影取文字的反色，把文字从背景里托出来。
        return usesDarkText == true
            ? .white.opacity(0.5)
            : .black.opacity(0.45)
    }

    var contrastShadowRadius: CGFloat {
        usesAdaptiveColors && sample?.needsContrastShadow == true ? 6 : 0
    }

    var contrastShadowYOffset: CGFloat {
        usesAdaptiveColors && sample?.needsContrastShadow == true ? 1 : 0
    }
}

enum 沉浸详情外观: String, CaseIterable, Identifiable {
    case standard = "default"
    case clear
    case reduced

    static let 设置键 = "immersiveDetailAppearance"

    /// iOS 26 以下没有 Liquid Glass，统一按“减少使用”的材质外观呈现。
    var 平台生效值: Self {
        if #available(iOS 26.0, *) {
            return self
        }
        return .reduced
    }

    var id: Self { self }

    var localizedTitle: String {
        switch self {
        case .standard: String(localized: "色调")
        case .clear: String(localized: "透明")
        case .reduced: String(localized: "减少使用")
        }
    }

    func glass(
        tint: Color? = nil,
        interactive: Bool = false
    ) -> 平台玻璃 {
        let base: 平台玻璃
        switch self {
        case .standard:
            base = .regular
        case .clear:
            base = .clear
        case .reduced:
            base = .regular
        }
        let tinted = base.tint(tint)
        return interactive ? tinted.interactive() : tinted
    }
}
