import SwiftUI

/// “账户”中的 PotatoVN连接：登录用户自己部署的 PotatoVN 同步服务器，把每天的游玩时长传入 Paper账户的游玩路径。
struct PotatoVN连接页面: View {
    @ObservedObject private var 连接 = PotatoVN连接.shared
    @ObservedObject private var account = PaperAccount账户.shared
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var errorMessage: String?
    @State private var confirmsDisconnect = false
    @FocusState private var focusedField: 输入项?

    private enum 输入项: Hashable { case 服务器, 用户名, 密码 }

    var body: some View {
        平台滚动页面 {
            Section {
                设置类别介绍(
                    title: "PotatoVN连接",
                    description: "从本地网络或互联网上的PotatoVN服务器获取游玩路径。",
                    systemImage: "server.rack",
                    color: .brown
                )
            }

            if !已登录Paper账户 {
                Section {
                    NavigationLink("Paper账户") {
                        PaperAccount页面()
                    }
                } footer: {
                    Text("登录Paper账户以使用PotatoVN连接。")
                }
            } else if let info = 连接.信息, !连接.登录已过期 {
                已连接区域(info)
            } else {
                登录区域
            }
        }
        .平台分组列表样式()
        .navigationTitle("PotatoVN连接")
        .平台内联导航标题()
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            // 登录过期时保留服务器和用户名，只需重新输入密码
            if let info = 连接.信息, server.isEmpty {
                server = info.服务器.absoluteString
                username = info.用户名
            }
        }
        .alert("要断开与PotatoVN的连接吗？", isPresented: $confirmsDisconnect) {
            Button("取消", role: .cancel) {}
            Button("断开连接", role: .destructive) { 连接.断开连接() }
        } message: {
            Text("已添加的游玩路径将保留。")
        }
        .alert("PotatoVN连接", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
    }

    private var 已登录Paper账户: Bool { PotatoVN连接.Paper账户已登录 }

    @ViewBuilder
    private func 已连接区域(_ info: PotatoVN连接.连接信息) -> some View {
        Section {
            LabeledContent("服务器") {
                Text(verbatim: info.服务器.absoluteString)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            LabeledContent("用户名") {
                Text(verbatim: info.显示名称.flatMap { $0.isEmpty ? nil : $0 } ?? info.用户名)
            }
            LabeledContent("上次同步") {
                if 连接.正在同步 {
                    ProgressView()
                } else if let date = 连接.上次同步 {
                    Text(verbatim: 中西文间距.去除空格(date.formatted(.relative(presentation: .named))))
                } else {
                    Text("从未")
                }
            }
        } footer: {
            if let error = 连接.错误 {
                Text(verbatim: error)
            }
        }

        Section {
            Button("立即同步") {
                Task { await PaperVNSync中心.shared.同步PotatoVN() }
            }
            .disabled(连接.正在同步)
            NavigationLink("游玩路径") {
                游玩路径页面()
            }
        } footer: {
            Text("PotatoVN只记录每日游玩时长，因此这些时间不会显示在“游玩时段”中。")
        }

        Section {
            Button("断开连接", role: .destructive) { confirmsDisconnect = true }
        } footer: {
            Text("已添加的游玩路径将保留。")
        }
    }

    @ViewBuilder
    private var 登录区域: some View {
        if 连接.登录已过期 {
            Section {
                Text("登录已过期。请重新登录PotatoVN。")
                    .foregroundStyle(.secondary)
            }
        }

        Section {
            TextField("服务器地址", text: $server, prompt: Text(verbatim: "192.168.1.10:8080"))
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: .服务器)
                .submitLabel(.next)
                .onSubmit { focusedField = .用户名 }
        } header: {
            Text("服务器")
        }

        Section {
            TextField("用户名", text: $username)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: .用户名)
                .submitLabel(.next)
                .onSubmit { focusedField = .密码 }
            SecureField("密码", text: $password)
                .textContentType(.password)
                .focused($focusedField, equals: .密码)
                .submitLabel(.go)
                .onSubmit(login)
        } header: {
            Text("PotatoVN账户")
        }

        Section {
            Button(action: login) {
                HStack {
                    Text("登录")
                    if 连接.正在登录 {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(连接.正在登录 || server.trimmingCharacters(in: .whitespaces).isEmpty || username.isEmpty || password.isEmpty)
        }
    }

    private func login() {
        guard !连接.正在登录, !server.isEmpty, !username.isEmpty, !password.isEmpty else { return }
        focusedField = nil
        Task {
            do {
                try await 连接.登录(服务器: server, 用户名: username, 密码: password)
                password = ""
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
