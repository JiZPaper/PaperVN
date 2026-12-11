import SwiftUI

/// Today 顶部“过去一天的摘要”（编辑维护的 digest）。iOS 每天第一次打开时弹出分页简报；
/// Mac 上不在启动时弹窗，摘要直接放在 Today 的问候下面，像一张分组列表：
/// 每行是一句摘要和灰色补充说明，搭配的作品或角色显示在左侧，写了介绍的行可以点按打开介绍页。
/// 简报的其他几页（Today 卡片、今日更新、生日）本来就是 Today 页面上的栏目。
struct MacToday摘要栏目: View {
    let 摘要: [Today摘要]
    @State private var 打开的摘要: Today摘要?

    var body: some View {
        if !摘要.isEmpty {
            Mac分区("过去一天的摘要") {
                VStack(spacing: 0) {
                    ForEach(Array(摘要.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider().padding(.leading, 74) }
                        Mac摘要行(item: item) { 打开的摘要 = item }
                    }
                }
                .background(.fill.quaternary, in: Mac圆角.卡片形状)
                .overlay { Mac圆角.卡片形状.strokeBorder(.separator.opacity(0.5), lineWidth: 0.5) }
            }
            .sheet(item: $打开的摘要) { item in
                if let introduction = item.introduction {
                    Mac摘要介绍页面(摘要: item, 介绍: introduction)
                }
            }
        }
    }
}

/// 一句摘要：左边是搭配的作品封面或角色头像（没有时是自己配的图），右边是文字。
private struct Mac摘要行: View {
    let item: Today摘要
    let onOpen: () -> Void

    @State private var 主题: Today摘要主题?

    var body: some View {
        let row = HStack(alignment: .center, spacing: 14) {
            缩略图
            VStack(alignment: .leading, spacing: 3) {
                Text(Today摘要文字.富文本(item.text))
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                if let detail = item.detail {
                    Text(Today摘要文字.富文本(detail))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if item.可以打开 {
                Image(systemName: "chevron.forward")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .task(id: item.subject.map { "\($0.type.rawValue):\($0.id)" }) {
            guard let subject = item.subject else { return }
            主题 = await Today摘要主题缓存.shared.读取(subject)
        }
        if item.可以打开 {
            Button(action: onOpen) { row }.buttonStyle(.plain)
        } else {
            row
        }
    }

    @ViewBuilder
    private var 缩略图: some View {
        let isCharacter = item.subject?.type == .character
        if item.subject != nil {
            let image = 主题?.图片
            Mac安全图片(image?.url, sexual: image?.sexual, violence: image?.violence)
                .frame(width: 44, height: isCharacter ? 44 : 60)
                .clipShape(isCharacter ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: Mac圆角.小封面, style: .continuous)))
                .frame(width: 46)
        } else if let image = item.image {
            Mac网络图片(image.url)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: Mac圆角.小封面, style: .continuous))
                .frame(width: 46)
        } else {
            Image(systemName: "text.quote")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 46, height: 44)
        }
    }
}

/// 摘要的介绍页：封面用自己配的图，没有时用搭配的作品封面或角色图片（与 iOS 相同）。
struct Mac摘要介绍页面: View {
    let 摘要: Today摘要
    let 介绍: Today介绍内容
    @Environment(\.dismiss) private var dismiss

    private var 封面: URL? {
        摘要.image?.url ?? 摘要.subject.flatMap { Today摘要主题缓存.shared.已缓存($0) }?.图片.url.flatMap(URL.init(string:))
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let 封面 {
                        Color.clear
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .overlay { Mac网络图片(封面) }
                            .clipShape(Mac圆角.卡片形状)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("过去一天的摘要")
                            .font(.caption.weight(.semibold))
                            .textCase(.uppercase)
                            .foregroundStyle(.secondary)
                        Text(Today摘要文字.富文本(摘要.text))
                            .font(.title2.weight(.bold))
                        if let detail = 摘要.detail {
                            Text(Today摘要文字.富文本(detail))
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(Array(介绍.blocks.enumerated()), id: \.offset) { _, block in
                        Text(Today摘要文字.富文本(block.markdown))
                            .font(block.style == .primary ? .body : .callout)
                            .foregroundStyle(block.style == .primary ? .primary : .secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let author = 介绍.author {
                        Text(verbatim: author)
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(26)
            }
            Divider()
            HStack {
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 620, height: 680)
    }
}
