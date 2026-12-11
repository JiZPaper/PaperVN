import SwiftUI

extension View {
    /// 编辑页有未保存的更改时轻点关闭按钮的确认。挂在关闭按钮上，从按钮展开；
    /// 视觉小说、其他作品的单部编辑页和资料库批量编辑页共用。
    func 放弃更改确认(
        isPresented: Binding<Bool>,
        message: LocalizedStringKey,
        保存: @escaping () -> Void,
        放弃: @escaping () -> Void
    ) -> some View {
        confirmationDialog("要放弃更改吗？", isPresented: isPresented, titleVisibility: .visible) {
            Button("保存更改", action: 保存)
            Button("放弃更改", role: .destructive, action: 放弃)
        } message: {
            Text(message)
        }
    }
}
