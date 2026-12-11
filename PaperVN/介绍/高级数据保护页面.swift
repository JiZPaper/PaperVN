import AuthenticationServices
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// 开启高级数据保护的弹出页面：（关于高级数据保护 →）恢复密钥 → 确认恢复密钥。确认无误后才真正开启。
struct 高级数据保护设置流程: View {
    enum 起始页: Identifiable {
        case 介绍, 恢复密钥
        var id: Self { self }
    }

    let 起点: 起始页
    @Environment(\.authorizationController) private var authorizationController
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.dismiss) private var dismiss
    @State private var path: [步骤] = []
    /// 整个流程只生成一次，返回上一步再继续看到的还是同一个恢复密钥。
    @State private var recoveryKey: String?
    @State private var generationError: String?

    private enum 步骤: Hashable { case 恢复密钥, 确认 }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let recoveryKey {
                    switch 起点 {
                    case .介绍: 关于高级数据保护页面 { path.append(.恢复密钥) }
                    case .恢复密钥: 恢复密钥页面(recoveryKey: recoveryKey) { path.append(.确认) }
                    }
                } else if let generationError {
                    ContentUnavailableView {
                        Label("无法生成恢复密钥", systemImage: "key.fill")
                    } description: {
                        Text(verbatim: generationError)
                    } actions: {
                        Button("重试", action: 生成恢复材料)
                    }
                } else {
                    ProgressView()
                }
            }
            .toolbar { 关闭按钮 }
            .navigationDestination(for: 步骤.self) { step in
                if let recoveryKey {
                switch step {
                case .恢复密钥: 恢复密钥页面(recoveryKey: recoveryKey) { path.append(.确认) }
                case .确认:
                    恢复密钥输入页面(标题: "确认恢复密钥", 说明: "输入你的恢复密钥以确认其已被安全保管。", 按钮: "完成") { input in
                        guard input == recoveryKey else { throw 高级数据保护.错误.恢复密钥不正确 }
                        let account = PaperAccount账户.shared
                        let credential: Paper账户登录凭证?
                        if account.已开启高级数据保护 {
                            credential = try await account.取得凭证(
                                account.已连接登录方式.first ?? .apple,
                                authorizationController: authorizationController,
                                webAuthenticationSession: webAuthenticationSession
                            )
                        } else { credential = nil }
                        try await account.开启高级数据保护(恢复密钥: recoveryKey, 验证: credential)
                        dismiss()
                    }
                }
                }
            }
        }
        .保护弹窗尺寸()
        .task { if recoveryKey == nil { 生成恢复材料() } }
    }

    private func 生成恢复材料() {
        do {
            recoveryKey = try 高级数据保护.生成恢复密钥()
            generationError = nil
        } catch { generationError = error.localizedDescription }
    }

    private var 关闭按钮: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button {
                dismiss()
            } label: {
                Label("取消", systemImage: "xmark")
            }
        }
    }
}

/// 在不是受信任设备的设备上输入恢复密钥。
struct 输入恢复密钥页面: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            恢复密钥输入页面(
                标题: "输入恢复密钥",
                说明: "此账户已打开高级数据保护。输入恢复密钥以在此设备上访问Paper Cloud数据。",
                按钮: "完成"
            ) { input in
                try await PaperAccount账户.shared.输入恢复密钥(input)
                dismiss()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("取消", systemImage: "xmark")
                    }
                }
            }
        }
        .保护弹窗尺寸()
    }
}

private struct 关于高级数据保护页面: View {
    let 继续: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                保护类别介绍(
                    title: "高级数据保护",
                    description: "开启后，你的Paper Cloud资料库与更改历史将受到端对端加密保护。",
                    systemImage: "lock.shield.fill",
                    color: .blue
                )
                .padding(.bottom, 8)

                Text("你的Paper Cloud资料库与更改历史在上传前加密，只有持有资料库密钥的受信任设备可以解密。")
                Text("公开投稿、第三方App上报的游玩路径和Paper Connect转发内容不在此端对端加密范围内。")
                Text("如果你无法访问自己的受信任设备，只有你自己可以使用恢复密钥来恢复这些数据。")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .navigationTitle("关于高级数据保护")
        .保护导航标题()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                主题色工具栏按钮(title: "继续", systemImage: "lock.fill", action: 继续)
            }
        }
    }
}

private struct 恢复密钥页面: View {
    let recoveryKey: String
    let 继续: () -> Void

    /// 每行最多4组，允许大字体继续换行。
    private var 行: [String] {
        let groups = 高级数据保护.格式化(recoveryKey).split(separator: "-").map(String.init)
        return stride(from: 0, to: groups.count, by: 4).map { groups[$0..<min($0 + 4, groups.count)].joined(separator: "-") }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                保护类别介绍(
                    title: "恢复密钥",
                    description: "恢复密钥是一个由52个字符组成的秘密代码，你可以使用它来恢复自己的Paper Cloud数据。请妥善保管此恢复密钥，如果你无法访问自己的受信任设备，开发者将没有加密密钥来协助你进行恢复。",
                    systemImage: "key.fill",
                    color: .gray
                )

                // 显示成两行，按住拷贝的是完整的一行
                Text(verbatim: 行.joined(separator: "\n"))
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contextMenu {
                        Button {
                            #if os(macOS)
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(高级数据保护.格式化(recoveryKey), forType: .string)
                            #else
                            UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: 高级数据保护.格式化(recoveryKey)]],
                                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                            #endif
                        } label: {
                            Label("拷贝", systemImage: "doc.on.doc")
                        }
                    }
                    .accessibilityLabel(Text(verbatim: recoveryKey.map(String.init).joined(separator: " ")))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .navigationTitle("恢复密钥")
        .保护导航标题()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                主题色工具栏按钮(title: "继续", systemImage: "arrow.right", action: 继续)
            }
        }
    }
}

private struct 恢复密钥输入页面: View {
    let 标题: LocalizedStringKey
    let 说明: LocalizedStringKey
    let 按钮: LocalizedStringKey
    var 禁止关闭 = false
    /// 传入规范化后的恢复密钥；抛出的错误显示在输入框下方。
    let 完成: (String) async throws -> Void

    @State private var input = ""
    @State private var errorMessage: String?
    @State private var isWorking = false
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                保护类别介绍(title: 标题, description: 说明, systemImage: "key.fill", color: .gray)

                VStack(alignment: .leading, spacing: 8) {
                    TextField(text: $input, axis: .vertical) {
                        Text("恢复密钥")
                    }
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                    .恢复密钥键盘()
                    .focused($focused)
                    .padding(16)
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .onChange(of: input) { errorMessage = nil }

                    if let errorMessage {
                        Text(verbatim: errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .navigationTitle(标题)
        .保护导航标题()
        .onAppear { focused = true }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isWorking {
                    ProgressView()
                } else {
                    主题色工具栏按钮(title: 按钮, systemImage: "checkmark", action: submit)
                        .disabled(高级数据保护.规范化(input) == nil)
                }
            }
        }
        .interactiveDismissDisabled(禁止关闭 || isWorking)
    }

    private func submit() {
        guard let key = 高级数据保护.规范化(input) else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await 完成(key)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// 工具栏右上角的主题色按钮。
private struct 主题色工具栏按钮: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Label(title, systemImage: systemImage)
        }
        button.buttonStyle(.glassProminent)
    }
}


private struct 保护类别介绍: View {
    let title: LocalizedStringKey
    let description: LocalizedStringKey
    let systemImage: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: systemImage).font(.largeTitle).foregroundStyle(color).accessibilityHidden(true)
            Text(title).font(.title2.bold())
            Text(description).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private extension View {
    @ViewBuilder func 保护弹窗尺寸() -> some View {
        #if os(macOS)
        self.frame(minWidth: 480, idealWidth: 560, minHeight: 480, idealHeight: 600)
        #else
        self.平台近全屏弹窗()
        #endif
    }
    @ViewBuilder func 保护导航标题() -> some View {
        #if os(macOS)
        self
        #else
        self.平台内联导航标题()
        #endif
    }
    @ViewBuilder func 恢复密钥键盘() -> some View {
        #if os(macOS)
        self.autocorrectionDisabled()
        #else
        self.textInputAutocapitalization(.characters).autocorrectionDisabled().keyboardType(.asciiCapable)
        #endif
    }
}
