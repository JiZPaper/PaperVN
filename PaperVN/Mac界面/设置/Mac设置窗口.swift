import AuthenticationServices
import StoreKit
import SwiftUI

/// “设置”窗口的标签页。从 Sidebar 底部的账户按钮打开时直接到“账户”。
@MainActor
@Observable
final class Mac设置窗口状态 {
    static let shared = Mac设置窗口状态()

    enum 页面: Hashable {
        case general, language, library, search, content, network, intelligence, storage, account, senkou
    }

    var 选择: 页面 = .general
}

/// Mac 的“设置”窗口（⌘,）。设置键与默认值和 iOS 的设置页面相同。
struct Mac设置窗口: View {
    @State private var 状态 = Mac设置窗口状态.shared

    var body: some View {
        // 和 Safari 一样：每个标签页宽度固定、高度按内容，切换时窗口跟着变（场景用 .contentSize）
        TabView(selection: $状态.选择) {
            Tab("通用", systemImage: "gearshape", value: Mac设置窗口状态.页面.general) {
                Mac通用设置()
            }
            Tab("语言与地区", systemImage: "globe", value: Mac设置窗口状态.页面.language) {
                Mac语言与地区设置()
            }
            Tab("资料库", systemImage: "square.stack", value: Mac设置窗口状态.页面.library) {
                Mac资料库设置()
            }
            Tab("搜索", systemImage: "magnifyingglass", value: Mac设置窗口状态.页面.search) {
                Mac搜索设置()
            }
            Tab("内容与安全", systemImage: "hand.raised", value: Mac设置窗口状态.页面.content) {
                Mac内容安全设置()
            }
            Tab("网络", systemImage: "network", value: Mac设置窗口状态.页面.network) {
                Mac网络设置()
            }
            Tab("Paper智能", systemImage: "sparkle", value: Mac设置窗口状态.页面.intelligence) {
                MacPaper智能设置()
            }
            Tab("储存空间", systemImage: "internaldrive", value: Mac设置窗口状态.页面.storage) {
                Mac储存空间设置()
            }
            Tab("账户", systemImage: "person.crop.circle", value: Mac设置窗口状态.页面.account) {
                Mac账户设置()
            }
            Tab("PaperVN Senkou", systemImage: "sparkles", value: Mac设置窗口状态.页面.senkou) {
                MacSenkou设置()
            }
        }
    }
}

// MARK: - 账户

struct MacPaper账户设置区: View {
    @EnvironmentObject private var auth: 用户登录
    @ObservedObject private var account = PaperAccount账户.shared
    @Environment(\.webAuthenticationSession) private var authenticator
    @Environment(\.authorizationController) private var authorizationController
    @State private var errorMessage: String?
    @State private var showsRecovery = false

    var body: some View {
        Section {
            LabeledContent {
                if account.isLoggedIn, !account.登录已过期 {
                    HStack(spacing: 10) {
                        Text(verbatim: account.资料?.nickname ?? String(localized: "已登录"))
                            .foregroundStyle(.secondary)
                        Button("退出登录") { Task { await account.退出登录() } }
                    }
                } else {
                    // 登录已过期时只能用连接着的登录方式回到这个账户
                    let methods = account.登录已过期 ? account.已连接登录方式 : account.可用登录方式
                    if methods.count == 1, let method = methods.first {
                        Button {
                            登录Paper账户(method)
                        } label: {
                            Paper账户登录方式标签(方式: method, 标题: Text(method.登录标题))
                        }
                        .disabled(account.正在登录)
                    } else {
                        Menu("登录…") {
                            ForEach(methods) { method in
                                Button {
                                    登录Paper账户(method)
                                } label: {
                                    Paper账户登录方式标签(方式: method, 标题: Text(method.登录标题))
                                }
                            }
                        }
                        .fixedSize()
                        .disabled(account.正在登录)
                    }
                }
            } label: {
                Mac设置标签("Paper账户")
            }
            if account.登录已过期 {
                LabeledContent { Mac设置说明("登录已过期") } label: { EmptyView() }
            }
            if account.isLoggedIn {
                高级数据保护开关(errorMessage: $errorMessage)
                if account.需要恢复密钥 { Button("输入恢复密钥") { showsRecovery = true } }
                LabeledContent {
                    Toggle("Paper Cloud", isOn: Binding(get: { account.自动备份 }, set: { account.自动备份 = $0 }))
                } label: { EmptyView() }
            }
            LabeledContent {
                Mac设置说明("Today推荐使用Paper账户。登录后，这台设备上的反馈和数据维护内容会转入账户。")
            } label: { EmptyView() }
        }
        .task(id: account.isLoggedIn) {
            if !account.isLoggedIn { await account.准备登录() }
            else { await account.刷新云端资料库() }
        }
        .sheet(isPresented: $showsRecovery) { 输入恢复密钥页面() }
        .alert("Paper账户", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
    }

    private func 登录Paper账户(_ method: Paper账户登录方式) {
        guard account.开始登录() else { return }
        Task {
            do {
                try await account.登录(
                    method,
                    vndbToken: auth.isLoggedIn ? auth.token : "",
                    authorizationController: authorizationController,
                    webAuthenticationSession: authenticator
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

/// 设置窗口的“账户”，首次介绍中也用它。
struct Mac账户设置: View {
    @EnvironmentObject private var auth: 用户登录
    @EnvironmentObject private var kunAccount: 鲲Galgame账户
    @EnvironmentObject private var bangumiAccount: Bangumi账户
    @EnvironmentObject private var myAnimeListAccount: MyAnimeList账户
    @EnvironmentObject private var aniListAccount: AniList账户
    @EnvironmentObject private var annictAccount: Annict账户
    @EnvironmentObject private var tmdbAccount: TMDB账户
    @Environment(\.webAuthenticationSession) private var authenticator
    @State private var 确认退出: 平台?
    @State private var 令牌登录: 平台?

    /// 与 iOS“账户”的顺序相同
    enum 平台: String, Identifiable, CaseIterable {
        case vndb, bangumi, myAnimeList, aniList, annict, tmdb, kun
        var id: Self { self }
        var 名称: String {
            switch self {
            case .vndb: "VNDB"
            case .bangumi: String(localized: "Bangumi番组计划")
            case .myAnimeList: "MyAnimeList"
            case .aniList: "AniList"
            case .annict: "Annict"
            case .tmdb: "TMDB"
            case .kun: String(localized: "鲲Galgame")
            }
        }
        /// 和 iOS 的“账户”相同
        var 退出提示: LocalizedStringKey {
            switch self {
            case .vndb: "要退出VNDB账户吗？"
            case .bangumi: "要退出Bangumi番组计划账户吗？"
            case .myAnimeList: "要退出MyAnimeList账户吗？"
            case .aniList: "要退出AniList账户吗？"
            case .annict: "要退出Annict账户吗？"
            case .tmdb: "要退出TMDB账户吗？"
            case .kun: "要退出鲲Galgame账户吗？"
            }
        }
        /// VNDB 与 TMDB 用令牌登录，其余在网页上授权
        var 用令牌: Bool { self == .vndb || self == .tmdb }
    }

    var body: some View {
        Form {
            MacPaper账户设置区()

            Section {
                ForEach(平台.allCases) { platform in
                    平台行(platform)
                }
                LabeledContent {
                    Mac设置说明("通过PaperVN Sync同步资料库中的动画、漫画与轻小说。")
                } label: { EmptyView() }
            }
        }
        .Mac设置页面()
        .sheet(item: $令牌登录) { platform in
            Mac令牌登录(平台: platform)
        }
        .alert(
            确认退出?.退出提示 ?? "",
            isPresented: Binding(get: { 确认退出 != nil }, set: { if !$0 { 确认退出 = nil } }),
            presenting: 确认退出
        ) { platform in
            Button("取消", role: .cancel) {}
            Button("退出登录", role: .destructive) { 退出(platform) }
        } message: { platform in
            if platform == .vndb { Text("退出后将无法使用资料库功能。") }
        }
        // 网页登录的平台：登录失败时各账户只记下错误，这里显示出来（不然点按“登录…”看起来没有反应）
        .alert(登录错误?.平台.名称 ?? "", isPresented: Binding(get: { 登录错误 != nil }, set: { if !$0 { 清除登录错误() } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(verbatim: 登录错误?.信息 ?? "")
        }
    }

    private var 登录错误: (平台: 平台, 信息: String)? {
        let errors: [(平台, String?)] = [
            (.bangumi, bangumiAccount.errorMessage), (.myAnimeList, myAnimeListAccount.errorMessage),
            (.aniList, aniListAccount.errorMessage), (.annict, annictAccount.errorMessage), (.kun, kunAccount.errorMessage),
        ]
        return errors.lazy.compactMap { platform, message in
            message.flatMap { $0.isEmpty ? nil : (platform, $0) }
        }.first
    }

    private func 清除登录错误() {
        bangumiAccount.errorMessage = nil
        myAnimeListAccount.errorMessage = nil
        aniListAccount.errorMessage = nil
        annictAccount.errorMessage = nil
        kunAccount.errorMessage = nil
    }

    private func 状态(_ platform: 平台) -> (已登录: Bool, 名字: String?) {
        switch platform {
        case .vndb: (auth.isLoggedIn, auth.username)
        case .bangumi: (bangumiAccount.isLoggedIn, bangumiAccount.profile?.displayName)
        case .myAnimeList: (myAnimeListAccount.isLoggedIn, myAnimeListAccount.profile?.name)
        case .aniList: (aniListAccount.isLoggedIn, aniListAccount.profile?.name)
        case .annict: (annictAccount.isLoggedIn, annictAccount.profile?.username)
        case .tmdb: (tmdbAccount.isLoggedIn, tmdbAccount.profile?.username)
        case .kun: (kunAccount.isLoggedIn, kunAccount.profile?.displayName)
        }
    }

    private func 平台行(_ platform: 平台) -> some View {
        let (loggedIn, name) = 状态(platform)
        return LabeledContent {
            HStack(spacing: 10) {
                if loggedIn {
                    Text(verbatim: name.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "已登录"))
                        .foregroundStyle(.secondary)
                    Button("退出登录") { 确认退出 = platform }
                } else {
                    Button("登录…") { 登录(platform) }
                }
            }
        } label: {
            Mac设置标签(verbatim: platform.名称)
        }
    }

    private func 登录(_ platform: 平台) {
        switch platform {
        case .vndb, .tmdb: 令牌登录 = platform
        case .bangumi: bangumiAccount.login(using: authenticator)
        case .myAnimeList: myAnimeListAccount.login(using: authenticator)
        case .aniList: aniListAccount.login(using: authenticator)
        case .annict: annictAccount.login(using: authenticator)
        case .kun: kunAccount.login(using: authenticator)
        }
    }

    private func 退出(_ platform: 平台) {
        switch platform {
        case .vndb: auth.logout()
        case .bangumi: bangumiAccount.logout()
        case .myAnimeList: myAnimeListAccount.logout()
        case .aniList: aniListAccount.logout()
        case .annict: annictAccount.logout()
        case .tmdb: tmdbAccount.logout()
        case .kun: kunAccount.logout()
        }
    }
}

/// VNDB、TMDB 的令牌登录：一张单独的表单，宽输入框、可以直接粘贴，下面说明令牌在哪里创建。
private struct Mac令牌登录: View {
    let 平台: Mac账户设置.平台

    @EnvironmentObject private var auth: 用户登录
    @EnvironmentObject private var tmdbAccount: TMDB账户
    @Environment(\.webAuthenticationSession) private var authenticator
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var 正在登录 = false
    @FocusState private var 聚焦: Bool

    private var 错误: String? { 平台 == .vndb ? auth.errorMessage : tmdbAccount.errorMessage }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(平台 == .vndb ? "使用VNDB账户登录" : "使用TMDB账户登录")
                .font(.title3.weight(.semibold))

            HStack(spacing: 8) {
                TextField("在此处粘贴Token…", text: $token)
                    .textFieldStyle(.plain)
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
                    .focused($聚焦)
                    .onSubmit(登录)
                if token.isEmpty {
                    Button {
                        token = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    } label: {
                        Label("粘贴", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.borderless)
                } else {
                    Button {
                        token = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(聚焦 ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: 聚焦 ? 2 : 1)
            }

            if let 错误 {
                Label(错误, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            Text(平台 == .vndb
                ? "你需要使用Token来登录VNDB。如果你还没有Token，可以在My Profile > Applications中创建。请为此Token开放所有权限，否则将无法对资料库进行操作。"
                : "你需要使用API读取访问令牌来登录TMDB。如果你还没有，可以在TMDB网站的Settings > API中申请。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button {
                    登录()
                } label: {
                    if 正在登录 { ProgressView().controlSize(.small) } else { Text("登录") }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || 正在登录)
            }
        }
        .padding(22)
        .frame(width: 460)
        .onAppear { 聚焦 = true }
    }

    private func 登录() {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        正在登录 = true
        Task {
            defer { 正在登录 = false }
            if 平台 == .vndb {
                await auth.login(with: value)
                if auth.isLoggedIn { dismiss() }
            } else {
                tmdbAccount.login(令牌: value, using: authenticator)
                dismiss()
            }
        }
    }
}

// MARK: - PaperVN Senkou

private struct MacSenkou设置: View {
    @ObservedObject private var senkou = PaperVNSenkou中心.shared

    var body: some View {
        // 设置窗口按内容定大小，这一页给固定尺寸
        内容
            .frame(width: Mac设置布局.宽度 + 64, height: 560)
    }

    @ViewBuilder
    private var 内容: some View {
        if !senkou.已确认 {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { _ = await senkou.确认解锁() }
        } else if senkou.已解锁 {
            VStack(spacing: 18) {
                MacSenkou说明()
                Label(
                    String(localized: senkou.由Premium解锁 ? "已购买PaperVN Premium" : "已订阅PaperVN Senkou"),
                    systemImage: "checkmark.seal.fill"
                )
                .font(.headline)
                .foregroundStyle(.green)
                if !senkou.由Premium解锁 {
                    Button("管理订阅") {
                        NSWorkspace.shared.open(URL(string: "https://apps.apple.com/account/subscriptions")!)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            MacSenkou订阅页面(隐藏后关闭: false)
        }
    }
}

/// PaperVN Senkou 的介绍。文案与 iOS 的 PaperVNSenkou说明 相同。
struct MacSenkou说明: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(String(localized: "PaperVN Senkou"))
                    .font(.title.bold())
                Text(String(localized: "于2030年12月1日前免费"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(.tint.opacity(0.12), in: Capsule())
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(String(localized: "为了PaperVN能在接下来4年中保持正常更新，PaperVN现采用“延迟免费”模式。即在2030年12月1日前App Store更新逐步开放部分功能为免费功能，直至所有功能全部免费。"))
                Text(String(localized: "所有代码遵循CC BY-SA 4.0许可协议开源，包括延迟免费功能。"))
                Text(String(localized: "当前已有功能不受影响。"))
            }
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 480)
    }
}

/// 订阅 PaperVN Senkou：试用与价格、订阅、恢复订阅、隐藏所有延迟免费功能。
struct MacSenkou订阅页面: View {
    var 隐藏后关闭 = true

    @ObservedObject private var senkou = PaperVNSenkou中心.shared
    @Environment(\.purchase) private var purchase
    @State private var product: Product?
    @State private var 可以免费试用 = false
    @State private var 载入失败 = false
    @State private var 正在购买 = false
    @State private var 正在恢复 = false
    @State private var 提示: String?

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                订阅内容
                    // 内容比窗口矮时在页面正中
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
        }
        .task { await 载入商品() }
        .alert(String(localized: "PaperVN Senkou"), isPresented: Binding(get: { 提示 != nil }, set: { if !$0 { 提示 = nil } })) {
            Button("好") { 提示 = nil }
        } message: {
            Text(verbatim: 提示 ?? "")
        }
    }

    private var 订阅内容: some View {
            VStack(spacing: 20) {
                MacSenkou说明()
                // 与 iOS 相同：订阅、隐藏所有延迟免费功能，下面是“服务条款 · 隐私政策 · 恢复订阅”
                VStack(spacing: 12) {
                    Button {
                        订阅()
                    } label: {
                        VStack(spacing: 0) {
                            if 正在购买 || (product == nil && !载入失败) {
                                ProgressView().controlSize(.small)
                            } else {
                                Text(verbatim: 按钮标题).font(.headline)
                                if let 副标题 = 按钮副标题 {
                                    Text(verbatim: 副标题).font(.caption)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    // Mac 上用标准按钮，不用液态玻璃
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(product == nil || 正在购买 || 正在恢复)

                    Button {
                        withAnimation { senkou.已选择隐藏.toggle() }
                    } label: {
                        Text(String(localized: senkou.已选择隐藏 ? "显示所有延迟免费功能" : "隐藏所有延迟免费功能"))
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    PaperVNSenkou条款链接(恢复订阅: 正在恢复 ? nil : { 恢复() })
                        .padding(.top, 4)

                    Text(String(localized: "订阅自动续期，可随时在App Store账户设置中取消。"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 360)
            }
            .padding(32)
    }

    private var 按钮标题: String {
        if 载入失败 { return String(localized: "App Store商品暂时不可用，请稍后再试。") }
        if 可以免费试用, let offer = product?.subscription?.introductoryOffer, offer.paymentMode == .freeTrial {
            return String(localized: "免费试用\(Self.时长文本(offer.period))")
        }
        return String(localized: "订阅")
    }

    private var 按钮副标题: String? {
        guard let product, let period = product.subscription?.subscriptionPeriod else { return nil }
        let price = Self.价格文本(product.displayPrice, period)
        return 按钮标题 == String(localized: "订阅") ? price : String(localized: "之后\(price)")
    }

    private static func 时长文本(_ period: Product.SubscriptionPeriod) -> String {
        var components = DateComponents()
        switch period.unit {
        case .day: components.day = period.value
        case .week: components.weekOfMonth = period.value
        case .month: components.month = period.value
        case .year: components.year = period.value
        @unknown default: components.month = period.value
        }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 1
        return 中西文间距.去除空格(formatter.string(from: components) ?? "")
    }

    private static func 价格文本(_ price: String, _ period: Product.SubscriptionPeriod) -> String {
        if period.value > 1 { return String(localized: "\(price)/\(时长文本(period))") }
        switch period.unit {
        case .day: return String(localized: "\(price)/天")
        case .week: return String(localized: "\(price)/周")
        case .year: return String(localized: "\(price)/年")
        default: return String(localized: "\(price)/月")
        }
    }

    private func 载入商品() async {
        do {
            let products = try await Product.products(for: [PaperVNSenkou中心.productID])
            product = products.first
            载入失败 = product == nil
            if let product { 可以免费试用 = await product.subscription?.isEligibleForIntroOffer ?? false }
        } catch {
            载入失败 = true
        }
    }

    private func 订阅() {
        guard let product else { return }
        正在购买 = true
        Task {
            defer { 正在购买 = false }
            do {
                switch try await purchase(product) {
                case let .success(.verified(transaction)):
                    await transaction.finish()
                    await senkou.刷新()
                case .success(.unverified):
                    提示 = String(localized: "购买验证失败，请稍后再试。")
                default:
                    break
                }
            } catch {
                提示 = error.localizedDescription
            }
        }
    }

    private func 恢复() {
        正在恢复 = true
        Task {
            defer { 正在恢复 = false }
            try? await AppStore.sync()
            await senkou.刷新()
            if !senkou.已解锁 { 提示 = String(localized: "没有找到可恢复的订阅。") }
        }
    }
}
