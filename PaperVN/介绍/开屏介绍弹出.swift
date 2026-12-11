import SwiftUI

struct 开屏介绍弹出: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var 窗口 = UUID()
    @State private var 当前页面: 开屏介绍?
    private let 状态 = 开屏弹窗状态.shared

    private var 待呈现: 开屏介绍? {
        guard scenePhase == .active, 状态.呈现窗口 == nil || 状态.呈现窗口 == 窗口 else { return nil }
        return 状态.项目
    }

    func body(content: Content) -> some View {
        content
            .task(id: 待呈现) {
                guard let 页面 = 待呈现 else { return }
                // 等主窗口准备好后再呈现；多个窗口同时启动时只有一个会取得弹窗。
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled, 待呈现 == 页面, 当前页面 == nil else { return }
                状态.呈现窗口 = 窗口
                当前页面 = 页面
            }
            .sheet(item: $当前页面, onDismiss: 释放窗口) { 页面 in
                介绍(页面) {
                    页面.完成()
                    当前页面 = nil
                }
                #if os(macOS)
                .frame(width: 560, height: 500)
                #else
                .平台近全屏弹窗()
                #endif
            }
            .onDisappear {
                当前页面 = nil
                释放窗口()
            }
    }

    private func 释放窗口() {
        guard 状态.呈现窗口 == 窗口 else { return }
        状态.项目 = 开屏介绍.下一项()
        状态.呈现窗口 = nil
    }

    @ViewBuilder
    private func 介绍(_ 页面: 开屏介绍, 完成: @escaping () -> Void) -> some View {
        switch 页面 {
        case .首次设置: 首次介绍页面(onFinish: 完成)
        #if os(iOS)
        case .延迟免费: 延迟免费说明页面(onFinish: 完成)
        case .新功能: 新功能介绍页面(onFinish: 完成)
        #endif
        }
    }
}
