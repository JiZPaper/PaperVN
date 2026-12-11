import Foundation
import Combine
import SwiftUI

struct 系统状态卡片: View {
    fileprivate static let previewServices: [系统状态服务] = [
        系统状态服务(
            id: .today,
            status: .available,
            impact: .none
        ),
        系统状态服务(
            id: .connect,
            status: .issue,
            impact: .partial,
            description: "部分用户可能无法同步账户信息。我们正在调查连接稳定性问题。",
            startAt: "2026-08-18T23:40:00+08:00",
            timePrecision: .datetime
        ),
        系统状态服务(
            id: .feedback,
            status: .outage,
            impact: .all,
            description: "反馈提交暂时不可用。",
            startAt: "2026-08-22",
            endAt: "2026-09-01",
            timePrecision: .date
        ),
        系统状态服务(
            id: .activity,
            status: .issue,
            impact: .partial,
            description: "中国大陆用户目前在使用此服务时可能遇到无法加载的问题。",
            startAt: "2026-08-22T09:00:00+08:00",
            timePrecision: .datetime
        )
    ]

    @Environment(\.locale) private var locale
    let document: 系统状态文档
    private let now: Date
    @State private var collapsedGroups: Set<String> = []

    init(document: 系统状态文档, now: Date = Date()) {
        self.document = document
        self.now = now
    }

    var body: some View {
        let currentIssues = services(status: .issue, planned: false)
        let currentOutages = services(status: .outage, planned: false)
        let plannedIssues = services(status: .issue, planned: true)
        let plannedOutages = services(status: .outage, planned: true)
        let groups = [
            (
                id: "currentIssues",
                title: String(localized: "当前有\(currentIssues.count)个服务出现问题"),
                services: currentIssues
            ),
            (
                id: "currentOutages",
                title: String(localized: "当前有\(currentOutages.count)个服务中断"),
                services: currentOutages
            ),
            (
                id: "plannedIssues",
                title: String(localized: "计划有\(plannedIssues.count)个服务出现问题"),
                services: plannedIssues
            ),
            (
                id: "plannedOutages",
                title: String(localized: "计划有\(plannedOutages.count)个服务中断"),
                services: plannedOutages
            )
        ].filter { !$0.services.isEmpty }

        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                if index > 0 {
                    Divider()
                }
                statusGroup(
                    id: group.id,
                    title: group.title,
                    services: group.services
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .平台卡片容器(
            background: Color.平台次级分组背景,
            stroke: .clear,
            cornerRadius: 28,
            lightModeShadowOpacity: 0,
            shadowRadius: 0,
            shadowY: 0
        )
        .animation(.snappy, value: collapsedGroups)
        .accessibilityElement(children: .contain)
    }

    private func services(
        status: 系统状态状态,
        planned: Bool
    ) -> [系统状态服务] {
        document.activeServices(at: now).filter {
            $0.status == status && $0.isPlanned(at: now) == planned
        }
    }

    @ViewBuilder
    private func statusGroup(
        id: String,
        title: String,
        services: [系统状态服务]
    ) -> some View {
        if !services.isEmpty {
            let isCollapsed = collapsedGroups.contains(id)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: title)
                        .font(.title3)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 8)

                    Button {
                        withAnimation(.snappy) {
                            if isCollapsed {
                                collapsedGroups.remove(id)
                            } else {
                                collapsedGroups.insert(id)
                            }
                        }
                    } label: {
                        Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                            .font(.body.weight(.semibold))
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        Text(isCollapsed ? "展开分组" : "收起分组")
                    )
                }

                if !isCollapsed {
                    Divider()

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(services.enumerated()), id: \.element.id) { index, service in
                            if index > 0 {
                                Divider()
                                    .padding(.vertical, 12)
                            }
                            serviceRow(service)
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    @ViewBuilder
    private func serviceRow(_ service: 系统状态服务) -> some View {
        HStack(alignment: .top, spacing: 12) {
            statusIcon(for: service.status)

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: service.displayName(localeIdentifier: locale.identifier))
                        .font(.headline)
                    Spacer(minLength: 8)
                    Text(verbatim: service.status.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(
                            service.status == .outage ? .red : .yellow
                        )
                }

                if let time = service.timeDescription(at: now) {
                    Text(verbatim: time)
                        .font(.subheadline.weight(.regular))
                        .foregroundStyle(.secondary)
                }

                if let impact = service.impact.title {
                    Text(impact)
                        .font(.subheadline.weight(.regular))
                        .foregroundStyle(.secondary)
                }

                if let description = service.cleanedDescription(
                    localeIdentifier: locale.identifier
                ) {
                    Text(verbatim: description)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func statusIcon(for status: 系统状态状态) -> some View {
        switch status {
        case .issue:
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color.yellow)
                .frame(width: 14, height: 14)
                .rotationEffect(.degrees(45))
                .padding(5)
                .accessibilityHidden(true)
        case .outage:
            Image(systemName: "triangle.fill")
                .font(.body.weight(.bold))
                .foregroundStyle(.red)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
        case .available:
            EmptyView()
        }
    }
}

struct 系统状态提示卡片: View {
    @Environment(\.locale) private var locale
    let notice: 系统状态提示

    // 系统版本没有这个符号时 Image(systemName:) 会留白
    private var iconName: String {
        UIImage(systemName: notice.icon) != nil ? notice.icon : "info.circle.fill"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iconName)
                .font(.title3)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 7) {
                Text(verbatim: notice.title.resolved(localeIdentifier: locale.identifier))
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                if let description = notice.cleanedDescription(localeIdentifier: locale.identifier) {
                    Text(verbatim: description)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .平台卡片容器(
            background: Color.平台次级分组背景,
            stroke: .clear,
            cornerRadius: 28,
            lightModeShadowOpacity: 0,
            shadowRadius: 0,
            shadowY: 0
        )
        .accessibilityElement(children: .combine)
    }
}

#Preview("长期提示") {
    系统状态提示卡片(
        notice: 系统状态提示(
            icon: "megaphone.fill",
            title: 系统状态本地化文本("长期提示标题"),
            description: 系统状态本地化文本("这里是后台填写的描述，可以显示多行文字。")
        )
    )
}

#Preview("系统状态卡片") {
    系统状态卡片(
        document: 系统状态文档(
            updatedAt: "2026-08-19T12:00:00+08:00",
            services: 系统状态卡片.previewServices
        ),
        now: Date()
    )
}
