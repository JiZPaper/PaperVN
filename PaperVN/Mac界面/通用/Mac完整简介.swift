import SwiftUI

/// 完整简介（视觉小说、动画、漫画、轻小说和角色详情共用，样式一致）：
/// 和其他弹窗（更多信息、Today 介绍）相同的结构：标题和正文在滚动区域里，底部分隔线下是“完成”。
/// 不用 NavigationStack 的工具栏：那样标题会被工具栏左侧推开、顶部多一条硬分隔线、底栏也更高。
struct Mac完整简介: View {
    let 标题: String
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: 标题)
                        .font(.title2.weight(.bold))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: text)
                        .font(.body)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            Divider()
            HStack {
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 420, idealHeight: 600)
    }
}
