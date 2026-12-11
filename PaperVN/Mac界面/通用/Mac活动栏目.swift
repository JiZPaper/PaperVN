import SwiftUI

/// 活动栏目（与 iOS 的 PaperVN活动栏目 相同）：Today 的“最近活动”，角色详情里声优的“活动”。
/// 卡片是图片加信息区，点按在浏览器中打开活动页面；横向书架用 Mac 的样式（悬停时两侧箭头）。
struct Mac活动栏目: View {
    let events: [PaperVN活动]
    let isLoading: Bool
    let hasLoaded: Bool
    let errorMessage: String?
    var cardScene: PaperVN活动卡片场景 = .today
    var 液态玻璃外观: 沉浸详情外观? = nil
    var 液态玻璃回退色调: Color? = nil
    var title: String?
    var hidesWhenEmpty = false
    var onRetry: (() -> Void)?

    var body: some View {
        if hidesWhenEmpty, events.isEmpty, hasLoaded, !isLoading, errorMessage == nil {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text(verbatim: title ?? (cardScene == .detail ? String(localized: "活动") : String(localized: "最近活动")))
                        // 和其他分区（Mac分区）的标题一样大
                        .font(.title3.weight(.semibold))
                    if isLoading && !events.isEmpty {
                        ProgressView().controlSize(.small)
                    }
                }

                if events.isEmpty, !hasLoaded || isLoading {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在加载…")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
                } else if events.isEmpty, let errorMessage {
                    不可用(title: "无法加载活动", systemImage: "wifi.exclamationmark", description: errorMessage, showsRetry: true)
                } else if events.isEmpty {
                    不可用(title: "无活动", systemImage: "calendar.badge.exclamationmark", description: nil, showsRetry: false)
                } else {
                    Mac横向书架(间距: 14) {
                        ForEach(events) { event in
                            Mac活动卡片(event: event, scene: cardScene, 液态玻璃外观: 液态玻璃外观, 液态玻璃回退色调: 液态玻璃回退色调)
                        }
                    }
                }
            }
        }
    }

    private func 不可用(title: LocalizedStringKey, systemImage: String, description: String?, showsRetry: Bool) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let description { Text(verbatim: description) }
        } actions: {
            if showsRetry, let onRetry {
                Button("重试", action: onRetry)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .background(Color.secondary.opacity(0.07), in: Mac圆角.卡片形状)
    }
}

private struct Mac活动卡片: View {
    let event: PaperVN活动
    let scene: PaperVN活动卡片场景
    let 液态玻璃外观: 沉浸详情外观?
    let 液态玻璃回退色调: Color?

    @Environment(\.locale) private var locale

    /// 卡片整体已经按卡片圆角裁切，信息区本身不另加圆角（否则底部两角和卡片的圆角对不上）
    private var 信息形状: Rectangle { Rectangle() }

    var body: some View {
        Group {
            if let url = event.destinationURL {
                Link(destination: url) { 内容 }
            } else {
                内容
            }
        }
        .buttonStyle(.plain)
        .frame(width: 260, alignment: .leading)
    }

    private var 内容: some View {
        VStack(alignment: .leading, spacing: 0) {
            Mac网络图片(URL(string: event.imageURL ?? ""))
                .frame(width: 260, height: 146)
                .background(Color.secondary.opacity(0.12))
                .clipped()
                .Mac书架图片()
            信息
        }
        .overlay {
            Mac圆角.卡片形状
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
        .clipShape(Mac圆角.卡片形状)
    }

    @ViewBuilder
    private var 信息: some View {
        let content = VStack(alignment: .leading, spacing: 6) {
            Mac标题文本(标题工具.获取主标题(titles: nil, defaultTitle: event.name, 偏好: .original, 回退: .original), 基础大小: 15, 粗体: true, 日文字体: "HiraginoSans-W5")
                .lineLimit(3)
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "calendar").frame(width: 16)
                Text(verbatim: [event.dateText(locale: locale), event.timeText(locale: locale)].compactMap { $0 }.joined(separator: " "))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            if let place = event.placeName, !place.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "mappin.and.ellipse").frame(width: 16)
                    Text(verbatim: place)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)

        switch scene {
        case .today:
            content.background(.fill.quaternary, in: 信息形状)
        case .detail:
            if let 液态玻璃外观 {
                content.Mac沉浸玻璃背景(液态玻璃外观, fallbackTint: 液态玻璃回退色调, in: 信息形状)
            } else {
                content.background(.regularMaterial, in: 信息形状)
            }
        }
    }
}
