import SwiftUI

/// Mac 版统一的圆角。所有卡片（封面、海报、截屏、故事、活动、详情页的面板）都用“卡片”，
/// 只有列表里很小的封面用“小封面”；胶囊和圆形按形状本身。
enum Mac圆角 {
    static let 卡片: CGFloat = 16
    static let 小封面: CGFloat = 4

    static var 卡片形状: RoundedRectangle { RoundedRectangle(cornerRadius: 卡片, style: .continuous) }
}

/// 详情页书架里的媒体卡片（与 iPad 相同：图片铺满，底部渐暗，上面写标题和一行说明）。
/// 角色、系列、相关作品、登场作品都用它。
struct Mac媒体卡片: View {
    let 图片: String?
    var 色情: Double?
    var 暴力: Double?
    let 标题: AttributedString
    var 说明: String?

    var body: some View {
        Mac安全图片(图片, sexual: 色情, violence: 暴力)
            .frame(width: 沉浸详情布局.媒体卡片宽度, height: 沉浸详情布局.媒体卡片高度)
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.42),
                        .init(color: .black.opacity(0.24), location: 0.64),
                        .init(color: .black.opacity(0.88), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(标题)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if let 说明, !说明.isEmpty {
                        Text(verbatim: 说明)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(1)
                    }
                }
                .padding(10)
                .allowsHitTesting(false)
            }
            .clipShape(Mac圆角.卡片形状)
            .overlay { Mac圆角.卡片形状.strokeBorder(.white.opacity(0.1), lineWidth: 0.5) }
            .contentShape(Mac圆角.卡片形状)
    }
}

extension Mac媒体卡片 {
    /// 作品标题：语言取自来源，日文用冬青黑体 W6
    static func 作品标题(_ title: 标题工具.标题结果) -> AttributedString {
        标题工具.生成富文本(
            文本: title.text, isJapanese: title.isJapanese, 基础大小: 14, 是粗体: true,
            日文字体名称: "HiraginoSans-W6", 系统字体粗细: .bold, 语言代码: title.languageCode
        )
    }

    /// 人名（角色、声优）：按“制作人员语言”设置，空格视为日语
    static func 人名(_ name: String, original: String?, 偏好: 制作人员语言) -> AttributedString {
        标题工具.生成富文本(
            文本: 人物名称工具.显示名称(name: name, original: original, 偏好: 偏好),
            isJapanese: 偏好 == .original, 基础大小: 14, 是粗体: true,
            日文字体名称: "HiraginoSans-W6", 系统字体粗细: .bold, 语言来源已知: false, 空格视为日语: true
        )
    }
}
