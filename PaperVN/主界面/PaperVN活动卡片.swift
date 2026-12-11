import Foundation
import Combine
import SQLite3
import SwiftUI

private extension View {
    @ViewBuilder
    func PaperVN活动横向书架适配(horizontalInset: CGFloat) -> some View {
        if 平台.宽屏设备 {
            self.平台横向书架(内容边距: horizontalInset, 窄窗口溢出: true)
        } else {
            self
                .padding(.horizontal, -horizontalInset)
                .contentMargins(
                    .horizontal,
                    horizontalInset,
                    for: .scrollContent
                )
                .scrollClipDisabled()
        }
    }

}

struct PaperVN活动栏目: View {
    let events: [PaperVN活动]
    let isLoading: Bool
    let hasLoaded: Bool
    let errorMessage: String?
    var cardScene: PaperVN活动卡片场景 = .today
    var 液态玻璃外观: 沉浸详情外观? = nil
    var 液态玻璃回退色调: Color? = nil
    var title: String?
    var horizontalInset: CGFloat = 20
    var hidesWhenEmpty = false
    var onRetry: (() -> Void)?

    @Environment(\.locale) private var locale
    @Environment(\.legibilityWeight) private var legibilityWeight
    @ScaledMetric(relativeTo: .title2)
    private var sectionTitleSize: CGFloat = 22

    var body: some View {
        if hidesWhenEmpty,
           events.isEmpty,
           hasLoaded,
           !isLoading,
           errorMessage == nil {
            EmptyView()
        } else {
            activityContent
        }
    }

    private var activityContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                sectionTitle
                if isLoading && !events.isEmpty {
                    ProgressView().controlSize(.small)
                }
            }

            if events.isEmpty, !hasLoaded || isLoading {
                loadingContent
            } else if events.isEmpty, let errorMessage {
                unavailableContent(
                    title: "无法加载活动",
                    systemImage: "wifi.exclamationmark",
                    description: errorMessage,
                    showsRetry: true
                )
            } else if events.isEmpty {
                unavailableContent(
                    title: "无活动",
                    systemImage: "calendar.badge.exclamationmark",
                    description: nil,
                    showsRetry: false
                )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(
                        alignment: .top,
                        spacing: 14
                    ) {
                        ForEach(events) { event in
                            PaperVN活动卡片(
                                event: event,
                                scene: cardScene,
                                液态玻璃外观: 液态玻璃外观,
                                液态玻璃回退色调: 液态玻璃回退色调
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
                .PaperVN活动横向书架适配(
                    horizontalInset: horizontalInset
                )
            }
        }
    }

    private var sectionTitle: some View {
        let sectionTitleText = self.title ?? (cardScene == .detail
            ? String(localized: "活动")
            : String(localized: "最近活动"))
        return Text(
            标题工具.生成富文本(
                文本: sectionTitleText,
                isJapanese: locale.identifier
                    .replacingOccurrences(of: "_", with: "-")
                    .lowercased()
                    .hasPrefix("ja"),
                基础大小: sectionTitleSize,
                是粗体: true,
                日文字体名称: "HiraginoSans-W6",
                系统字体粗细: .bold,
                语言来源已知: true,
                语言代码: locale.identifier,
                精确字号: true,
                辅助功能粗体: legibilityWeight == .bold
            )
        )
    }

    private var loadingContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在加载…")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(
                    alignment: .top,
                    spacing: 14
                ) {
                    ForEach(0..<3, id: \.self) { _ in
                        PaperVN活动加载骨架卡片(scene: cardScene)
                    }
                }
                .padding(.vertical, 2)
            }
            .PaperVN活动横向书架适配(
                horizontalInset: horizontalInset
            )
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func unavailableContent(
        title: LocalizedStringKey,
        systemImage: String,
        description: String?,
        showsRetry: Bool
    ) -> some View {
        Group {
            if showsRetry, let onRetry {
                平台内容不可用视图 {
                    Label(title, systemImage: systemImage)
                } description: {
                    if let description {
                        Text(verbatim: description)
                    }
                } actions: {
                    Button("重试", action: onRetry)
                }
            } else {
                平台内容不可用视图(title, systemImage: systemImage)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .padding(12)
        .background(
            Color.平台次级分组背景,
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
    }
}

struct PaperVN活动卡片: View {
    let event: PaperVN活动
    let scene: PaperVN活动卡片场景
    let 液态玻璃外观: 沉浸详情外观?
    let 液态玻璃回退色调: Color?

    @Environment(\.locale) private var locale

    private var displayedTitle: 标题工具.标题结果 {
        标题工具.获取主标题(
            titles: nil,
            defaultTitle: event.name,
            偏好: .original,
            回退: .original
        )
    }

    private var informationShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            cornerRadii: .init(
                topLeading: 0,
                bottomLeading: 28,
                bottomTrailing: 28,
                topTrailing: 0
            ),
            style: .continuous
        )
    }

    var body: some View {
        Group {
            if let destinationURL = event.destinationURL {
                Link(destination: destinationURL) { content }
            } else {
                content
            }
        }
        .buttonStyle(.plain)
        .frame(width: 260, alignment: .leading)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            CachedAsyncImage(url: URL(string: event.imageURL ?? ""), contentMode: .fill)
                .frame(width: 260, height: 146)
                .background(Color.secondary.opacity(0.12))
                .clipped()

            informationContent
        }
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    @ViewBuilder
    private var informationContent: some View {
        let content = VStack(alignment: .leading, spacing: 6) {
                多语言列表文本(
                    displayedTitle,
                    层级: .主标题,
                    日文字体名称: "HiraginoSans-W5",
                    语言来源已知: false
                )
                    .lineLimit(3)

                HStack(alignment: .top, spacing: 6) {
                    eventMetadataIcon("calendar")

                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 4) {
                            eventDateText(event.dateText(locale: locale))
                            if let timeText = event.timeText(locale: locale) {
                                eventTimeText(timeText)
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: event.dateText(locale: locale))
                                .fixedSize(horizontal: false, vertical: true)
                            if let timeText = event.timeText(locale: locale) {
                                eventTimeText(timeText)
                            }
                        }
                    }
                    .layoutPriority(1)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)

                if let placeName = event.placeName, !placeName.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        eventMetadataIcon("mappin.and.ellipse")
                        Text(verbatim: placeName)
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
            content.background(
                Color.平台次级分组背景,
                in: informationShape
            )
        case .detail:
            if let 液态玻璃外观 {
                content.沉浸详情玻璃背景(
                    液态玻璃外观,
                    fallbackTint: 液态玻璃回退色调,
                    in: informationShape
                )
            } else {
                content.background(
                    .regularMaterial,
                    in: informationShape
                )
            }
        }
    }

    private func eventMetadataIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.caption.weight(.medium))
            .frame(width: 16, alignment: .center)
    }

    private func eventDateText(_ text: String) -> some View {
        Text(verbatim: text)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .allowsTightening(false)
    }

    private func eventTimeText(_ text: String) -> some View {
        Text(verbatim: text)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .allowsTightening(false)
    }
}

private struct PaperVN活动加载骨架卡片: View {
    let scene: PaperVN活动卡片场景

    private var informationShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            cornerRadii: .init(
                topLeading: 0,
                bottomLeading: 28,
                bottomTrailing: 28,
                topTrailing: 0
            ),
            style: .continuous
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.secondary.opacity(0.12)
                .frame(width: 260, height: 146)

            informationPlaceholder
        }
        .frame(width: 260, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    @ViewBuilder
    private var informationPlaceholder: some View {
        let content = VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.secondary.opacity(0.22))
                .frame(width: 208, height: 16)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.secondary.opacity(0.18))
                .frame(width: 176, height: 12)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.secondary.opacity(0.16))
                .frame(width: 132, height: 12)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)

        switch scene {
        case .today:
            content.background(
                Color.平台次级分组背景,
                in: informationShape
            )
        case .detail:
            content.background(
                .regularMaterial,
                in: informationShape
            )
        }
    }
}
