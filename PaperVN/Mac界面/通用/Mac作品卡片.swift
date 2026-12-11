import SwiftUI

/// 网格和书架里的作品：封面在上，标题和一行说明在下。
struct Mac作品卡片: View {
    let 封面: String?
    var 色情: Double?
    var 暴力: Double?
    var 额外限制 = false
    let 标题: 标题工具.标题结果
    var 说明: String?
    var 宽度: CGFloat?
    var 宽高比: CGFloat = 0.7
    var 角标: String?
    var 圆角: CGFloat = Mac圆角.卡片

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Mac安全图片(封面, sexual: 色情, violence: 暴力, 额外限制: 额外限制)
                .aspectRatio(宽高比, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 圆角, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 圆角, style: .continuous)
                        .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
                }
                .overlay(alignment: .topTrailing) {
                    if let 角标 {
                        Image(systemName: 角标)
                            .font(.caption.weight(.semibold))
                            .padding(5)
                            .background(.regularMaterial, in: Circle())
                            .padding(6)
                    }
                }
                .shadow(color: .black.opacity(0.1), radius: 4, y: 3)
                .Mac书架图片()
            Mac标题文本(标题, 基础大小: 14, 粗体: true, 日文字体: "HiraginoSans-W5")
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let 说明, !说明.isEmpty {
                Text(verbatim: 说明)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(width: 宽度, alignment: .topLeading)
        .contentShape(Rectangle())
    }
}

/// 角色：圆形头像加名字。
struct Mac角色卡片: View {
    let 图片: 角色图片?
    let 名字: String
    let 原名: String?
    var 说明: String?
    var 宽度: CGFloat = 96

    var body: some View {
        VStack(spacing: 6) {
            Mac安全图片(图片?.url, sexual: 图片?.sexual, violence: 图片?.violence)
                .frame(width: 宽度, height: 宽度)
                .clipShape(Circle())
                .overlay { Circle().strokeBorder(.separator.opacity(0.6), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.08), radius: 3, y: 2)
                .Mac书架图片()
            Mac人名文本(name: 名字, original: 原名, 基础大小: 13, 粗体: true, 日文字体: "HiraginoSans-W6")
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if let 说明 {
                Text(verbatim: 说明)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(width: 宽度 + 16)
        .contentShape(Rectangle())
    }
}

extension 视觉小说搜索结果 {
    /// 卡片下面的一行：开发商与年份
    var Mac说明: String {
        let developer = developers?.first?.name
        let year = released.map { String($0.prefix(4)) }
        return [developer, year].compactMap { $0 }.joined(separator: " · ")
    }
}

extension 探索视觉小说 {
    var Mac入口: Mac视觉小说入口 {
        Mac视觉小说入口(id: id, 标题: title, 多语言标题: 详情多语言标题, 封面: image?.url, 封面色情: image?.sexual, 封面暴力: image?.violence)
    }

    var Mac说明: String {
        let developer = developers?.first?.name
        let year = released.map { String($0.prefix(4)) }
        return [developer, year].compactMap { $0 }.joined(separator: " · ")
    }
}

/// 网格的列
enum Mac网格 {
    static let 作品列 = [GridItem(.adaptive(minimum: 140, maximum: 180), spacing: 18, alignment: .top)]
    static let 角色列 = [GridItem(.adaptive(minimum: 112, maximum: 130), spacing: 12, alignment: .top)]
}
