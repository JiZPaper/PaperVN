import AuthenticationServices
import SwiftUI

/// iOS账户页面、Mac设置与功能介绍共用。操作成功后才改变开关状态。
struct 高级数据保护开关: View {
    @Binding var errorMessage: String?
    @ObservedObject private var account = PaperAccount账户.shared
    @Environment(\.authorizationController) private var authorizationController
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var confirmsProtection = false
    @State private var confirmsDisablingProtection = false
    @State private var protectionSetup: 高级数据保护设置流程.起始页?
    @State private var isWorking = false

    var body: some View {
        Toggle("高级数据保护", isOn: Binding(
            get: { account.已开启高级数据保护 },
            set: { if $0 { confirmsProtection = true } else { confirmsDisablingProtection = true } }
        ))
        .disabled(isWorking || account.需要恢复密钥)
        .alert("为你的数据负责", isPresented: $confirmsProtection) {
            Button("取消", role: .cancel) {}
            Button("进一步了解") { protectionSetup = .介绍 }
            Button("继续") { protectionSetup = .恢复密钥 }
        } message: {
            Text("如果你无法访问自己的受信任设备，开发者将没有加密密钥来协助你进行恢复；你需要使用自己的恢复密钥。由于你的大多数Paper Cloud数据将受端对端加密保护，因此PaperVN将引导你设置一个恢复密钥。")
        }
        .alert("要关闭高级数据保护吗？", isPresented: $confirmsDisablingProtection) {
            Button("取消", role: .cancel) {}
            if account.已连接登录方式.count > 1 {
                ForEach(account.已连接登录方式) { method in
                    Button { disableProtection(method) } label: { Text(method.登录标题) }
                }
            } else {
                Button("关闭高级数据保护") { disableProtection(account.已连接登录方式.first ?? .apple) }
            }
        } message: {
            Text("关闭后，服务器将能够解密和恢复你的Paper Cloud资料库。上传前加密与本地文件加密仍会保留。")
        }
        .sheet(item: $protectionSetup) { start in 高级数据保护设置流程(起点: start) }
        if account.已开启高级数据保护 && !account.需要恢复密钥 {
            Button("更新恢复密钥") { protectionSetup = .恢复密钥 }
                .disabled(isWorking)
        }
    }

    private func disableProtection(_ method: Paper账户登录方式) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                let credential = try await account.取得凭证(method, authorizationController: authorizationController, webAuthenticationSession: webAuthenticationSession)
                try await account.关闭高级数据保护(验证: credential)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
