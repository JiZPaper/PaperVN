import AppKit
import SwiftUI

/// Today 顶部的长期提示（后台填写，与 iOS 的 系统状态提示卡片 相同）。
struct Mac系统状态提示卡片: View {
    @Environment(\.locale) private var locale
    let notice: 系统状态提示

    // 系统版本没有这个符号时 Image(systemName:) 会留白
    private var iconName: String {
        NSImage(systemSymbolName: notice.icon, accessibilityDescription: nil) != nil ? notice.icon : "info.circle.fill"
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
        .background(.fill.quaternary, in: Mac圆角.卡片形状)
        .accessibilityElement(children: .combine)
    }
}

/// 有服务出现问题、中断或计划维护时显示（与 iOS 的 系统状态卡片 相同）：按“当前/计划”“问题/中断”分组，可以收起。
struct Mac系统状态卡片: View {
    @Environment(\.locale) private var locale
    let document: 系统状态文档
    let now: Date
    @State private var collapsedGroups: Set<String> = []

    var body: some View {
        let currentIssues = services(status: .issue, planned: false)
        let currentOutages = services(status: .outage, planned: false)
        let plannedIssues = services(status: .issue, planned: true)
        let plannedOutages = services(status: .outage, planned: true)
        let groups = [
            (id: "currentIssues", title: String(localized: "当前有\(currentIssues.count)个服务出现问题"), services: currentIssues),
            (id: "currentOutages", title: String(localized: "当前有\(currentOutages.count)个服务中断"), services: currentOutages),
            (id: "plannedIssues", title: String(localized: "计划有\(plannedIssues.count)个服务出现问题"), services: plannedIssues),
            (id: "plannedOutages", title: String(localized: "计划有\(plannedOutages.count)个服务中断"), services: plannedOutages),
        ].filter { !$0.services.isEmpty }

        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                if index > 0 { Divider() }
                statusGroup(id: group.id, title: group.title, services: group.services)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.fill.quaternary, in: Mac圆角.卡片形状)
        .animation(.snappy, value: collapsedGroups)
        .accessibilityElement(children: .contain)
    }

    private func services(status: 系统状态状态, planned: Bool) -> [系统状态服务] {
        document.activeServices(at: now).filter { $0.status == status && $0.isPlanned(at: now) == planned }
    }

    @ViewBuilder
    private func statusGroup(id: String, title: String, services: [系统状态服务]) -> some View {
        let isCollapsed = collapsedGroups.contains(id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: title)
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button {
                    withAnimation(.snappy) {
                        if isCollapsed { collapsedGroups.remove(id) } else { collapsedGroups.insert(id) }
                    }
                } label: {
                    Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                        .font(.body.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(isCollapsed ? "展开分组" : "收起分组"))
            }
            if !isCollapsed {
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(services.enumerated()), id: \.element.id) { index, service in
                        if index > 0 { Divider().padding(.vertical, 12) }
                        serviceRow(service)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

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
                        .foregroundStyle(service.status == .outage ? .red : .yellow)
                }
                if let time = service.timeDescription(at: now) {
                    Text(verbatim: time)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let impact = service.impact.title {
                    Text(impact)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let description = service.cleanedDescription(localeIdentifier: locale.identifier) {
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
