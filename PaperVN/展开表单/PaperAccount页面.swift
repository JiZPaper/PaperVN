import AuthenticationServices
import SwiftUI

/// “账户”中的 Paper Account：登录与注销、昵称、登录方式、Paper Cloud。资料库设置中的“Paper Cloud”也进入此页面。
struct PaperAccount页面: View {
    @ObservedObject private var account = PaperAccount账户.shared
    @Environment(\.authorizationController) private var authorizationController
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var errorMessage: String?
    @State private var confirmsDeletion = false
    /// 删除账户前选择用哪个登录方式验证（连接了多个时）
    @State private var choosesVerification = false
    @State private var isDeleting = false
    @State private var entersRecoveryKey = false
    /// 要移除的登录方式；是最后一个时改为删除账户
    @State private var removingMethod: Paper账户登录方式?
    @State private var deletesWithLastMethod: Paper账户登录方式?
    @State private var isUpdatingMethods = false

    var body: some View {
        平台滚动页面 {
            Section {
                设置类别介绍(
                    title: "Paper账户",
                    description: "用于同步资料库、反馈、数据维护和Today推荐。删除PaperVN后重新登录即可恢复资料库。",
                    systemImage: "person.crop.circle.badge.checkmark",
                    color: .indigo
                )
            }

            if let profile = account.资料 {
                if account.登录已过期 {
                    Section {
                        // 只能用连接着的登录方式回到这个账户
                        Paper账户登录按钮(errorMessage: $errorMessage, 方式: account.已连接登录方式)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    } header: {
                        Text("登录已过期")
                    } footer: {
                        Text("重新登录以继续同步资料库。在此期间，资料库保留在此设备上。")
                    }
                }

                Section {
                    NavigationLink {
                        PaperAccount昵称页面(nickname: profile.nickname ?? "")
                    } label: {
                        LabeledContent("昵称") {
                            Text(verbatim: profile.nickname ?? String(localized: "未设置"))
                        }
                    }
                } footer: {
                    Text("")
                }

                signInMethodsSection

                paperCloudSection

                Section {
                    NavigationLink("使用Paper账户的App") {
                        已授权App页面()
                    }
                } footer: {
                    Text("第三方模拟器和其他App可以登录Paper账户以传入游玩路径。")
                }

                Section {
                    Button("退出登录") {
                        Task { await account.退出登录() }
                    }
                }

                Section {
                    Button("删除账户", role: .destructive) {
                        deletesWithLastMethod = nil
                        confirmsDeletion = true
                    }
                        .disabled(isDeleting)
                } footer: {
                    Text("抹掉所有使用痕迹并删除Paper账户。此操作无法撤销。")
                }
            } else {
                #if DEBUG
                // 调试：不登录预览高级数据保护的开关与设置流程（`-AdvancedDataProtectionSample`）
                if ProcessInfo.processInfo.arguments.contains("-AdvancedDataProtectionSample") { paperCloudSection }
                #endif
                Section {
                    Paper账户登录按钮(errorMessage: $errorMessage)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("")
                }
            }
        }
        .平台分组列表样式()
        .navigationTitle("Paper账户")
        .平台内联导航标题()
        .task(id: account.isLoggedIn) {
            if account.isLoggedIn {
                // 取得其他设备上更改的高级数据保护设置
                await account.刷新云端资料库()
                await account.刷新登录方式()
            } else {
                await account.准备登录()
            }
        }
        .alert("要删除Paper账户吗？", isPresented: $confirmsDeletion) {
            Button("取消", role: .cancel) {}
            Button("删除账户", role: .destructive) {
                if let method = deletesWithLastMethod {
                    deleteAccount(verifyingWith: method)
                } else if account.已连接登录方式.count > 1 {
                    choosesVerification = true
                } else {
                    deleteAccount(verifyingWith: account.已连接登录方式.first ?? .apple)
                }
            }
        } message: {
            if deletesWithLastMethod != nil {
                Text("这是唯一的登录方式。移除后将抹掉所有使用痕迹并删除Paper账户。此操作无法撤销。")
            } else {
                Text("抹掉所有使用痕迹并删除Paper账户。此操作无法撤销。")
            }
        }
        .confirmationDialog("验证身份", isPresented: $choosesVerification, titleVisibility: .visible) {
            ForEach(account.已连接登录方式) { method in
                Button(method.名称) { deleteAccount(verifyingWith: method) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("选择一个已连接的账户来验证身份。")
        }
        .alert(
            Text("要移除\(removingMethod?.名称 ?? "")吗？"),
            isPresented: Binding(get: { removingMethod != nil }, set: { if !$0 { removingMethod = nil } }),
            presenting: removingMethod
        ) { method in
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { removeMethod(method) }
        } message: { method in
            Text("移除后，将无法再通过\(method.名称)登录此Paper账户。")
        }
        .sheet(isPresented: $entersRecoveryKey) {
            输入恢复密钥页面()
        }
        .alert("Paper账户", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
    }

    private var paperCloudSection: some View {
        Section {
            Toggle("Paper Cloud", isOn: Binding(get: { account.自动备份 }, set: { account.自动备份 = $0 }))
            高级数据保护开关(errorMessage: $errorMessage)
            if account.已开启高级数据保护 && account.需要恢复密钥 {
                Button("输入恢复密钥") { entersRecoveryKey = true }
            }
        } footer: {
            if let error = account.备份错误 {
                Text(verbatim: error)
            } else if let progress = account.保护迁移状态 {
                if progress.pendingSnapshots > 0 || progress.pendingHistoryMonths > 0 {
                    Text("正在加密旧的云端副本。")
                } else if !progress.offsiteVerified {
                    Text("云端副本已加密，正在确认异地备份。")
                } else {
                    Text("资料库、更改历史与异地备份已受到端对端加密保护。")
                }
            } else {
                Text("将资料库上传到Paper Cloud，并在你的设备之间同步。")
            }
        }
    }

    /// 登录方式：连接着的每个平台都能登录此账户，可以随时添加或移除，至少留一个。
    private var signInMethodsSection: some View {
        Section {
            ForEach(account.已连接登录方式) { method in
                LabeledContent {
                    Button("移除") {
                        if account.已连接登录方式.count > 1 {
                            removingMethod = method
                        } else {
                            deletesWithLastMethod = method
                            confirmsDeletion = true
                        }
                    }
                    .buttonStyle(.borderless)
                    .disabled(isUpdatingMethods || isDeleting)
                } label: {
                    Paper账户登录方式标签(方式: method)
                }
            }
            if !account.可添加登录方式.isEmpty {
                Menu {
                    ForEach(account.可添加登录方式) { method in
                        Button {
                            addMethod(method)
                        } label: {
                            Paper账户登录方式标签(方式: method)
                        }
                    }
                } label: {
                    Text("添加登录方式…")
                }
                .disabled(isUpdatingMethods)
            }
        } header: {
            Text("登录方式")
        } footer: {
            Text("可以通过任一已连接的账户登录Paper账户。移除最后一个登录方式将删除Paper账户。")
        }
    }

    private func addMethod(_ method: Paper账户登录方式) {
        guard !isUpdatingMethods else { return }
        isUpdatingMethods = true
        Task {
            defer { isUpdatingMethods = false }
            do {
                let credential = try await account.取得凭证(
                    method, authorizationController: authorizationController, webAuthenticationSession: webAuthenticationSession
                )
                try await account.添加登录方式(credential)
            } catch {
                if !PaperAccount账户.是取消(error) { errorMessage = error.localizedDescription }
            }
        }
    }

    private func removeMethod(_ method: Paper账户登录方式) {
        guard !isUpdatingMethods else { return }
        isUpdatingMethods = true
        Task {
            defer { isUpdatingMethods = false }
            do {
                try await account.移除登录方式(method)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// 注销前通过一个连接着的登录方式重新验证，服务器核对它属于此账户。
    private func deleteAccount(verifyingWith method: Paper账户登录方式) {
        guard !isDeleting else { return }
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                let credential = try await account.取得凭证(
                    method, authorizationController: authorizationController, webAuthenticationSession: webAuthenticationSession
                )
                try await account.注销(credential)
            } catch {
                if !PaperAccount账户.是取消(error) { errorMessage = error.localizedDescription }
            }
        }
    }
}

/// 登录按钮：胶囊形，不用液态玻璃。“通过Apple登录”按 Sign in with Apple 的规范用黑色（深色模式白色），
/// Google、GitHub 用普通的带边框按钮配各自的标志。`方式` 为 nil 时显示服务器提供的全部登录方式。
/// Paper账户页面和新功能介绍共用。
struct Paper账户登录按钮: View {
    @Binding var errorMessage: String?
    var 方式: [Paper账户登录方式]? = nil

    @ObservedObject private var account = PaperAccount账户.shared
    @EnvironmentObject private var auth: 用户登录
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.authorizationController) private var authorizationController
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        VStack(spacing: 12) {
            ForEach(方式 ?? account.可用登录方式) { method in
                按钮(method)
            }
        }
    }

    @ViewBuilder
    private func 按钮(_ method: Paper账户登录方式) -> some View {
        let 按钮 = Button {
            signIn(method)
        } label: {
            Paper账户登录方式标签(方式: method, 标题: Text(method.登录标题))
                .font(.headline)
                .frame(maxWidth: .infinity)
                .foregroundStyle(method != .apple ? Color.primary : colorScheme == .dark ? Color.black : Color.white)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(account.正在登录)

        if method == .apple {
            按钮.buttonStyle(.borderedProminent).tint(colorScheme == .dark ? .white : .black)
        } else {
            按钮.buttonStyle(.bordered).tint(.gray)
        }
    }

    private func signIn(_ method: Paper账户登录方式) {
        // 点按时同步占住登录：连点时后面几次直接忽略（登录前要先联网取挑战，按钮来不及变成停用）
        guard account.开始登录() else { return }
        Task {
            do {
                try await account.登录(
                    method,
                    vndbToken: auth.isLoggedIn ? auth.token : "",
                    authorizationController: authorizationController,
                    webAuthenticationSession: webAuthenticationSession
                )
            } catch {
                if !PaperAccount账户.是取消(error) {
                    errorMessage = error.localizedDescription
                }
            }
            if !account.isLoggedIn || account.登录已过期 { await account.准备登录() }
        }
    }
}

private struct PaperAccount昵称页面: View {
    @State var nickname: String
    @State private var isSaving = false
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        平台滚动页面 {
            Section {
                TextField("昵称", text: $nickname)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                Text(verbatim: errorMessage ?? String(localized: "最多30个字符。"))
            }
        }
        .平台分组列表样式()
        .navigationTitle("昵称")
        .平台内联导航标题()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    isSaving = true
                    Task {
                        defer { isSaving = false }
                        do {
                            try await PaperAccount账户.shared.修改昵称(nickname)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                }
                .disabled(isSaving || nickname.count > 30)
            }
        }
    }
}

