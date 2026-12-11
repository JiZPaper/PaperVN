import AuthenticationServices
import Combine
import CryptoKit
import DeviceCheck
import Foundation
import SwiftUI

/// Paper Account：PaperVN 自己的账户，通过Apple、Google或GitHub登录，不设密码。
/// 一个账户可以连接多个登录方式，随时添加或移除；移除最后一个即删除账户。
/// 反馈、贡献翻译、Today 推荐用它识别用户；资料库会自动备份到它，删除 App 后重新登录即可恢复。
/// 服务器在 PaperVN服务/deploy/vps/papervn-account.mjs，接口与字段名两边保持一致。
enum PaperAccount配置 {
    static let 地址 = URL(string: "https://account.jizpaper.com/")!
    static let 自动备份键 = "paperAccountAutomaticBackup"
    static let 高级数据保护键 = "paperAccountAdvancedDataProtection"
    /// 账户资料的副本（不含令牌）：钥匙串暂时读不出来时（例如开机后还没解锁过）仍然知道登录的是哪个账户，资料库不会换成别人的。
    static let 资料副本键 = "paperAccountProfile"
    /// 登录已过期、需要重新登录。
    static let 登录已过期键 = "paperAccountSessionExpired"
    /// 服务器提供的登录方式（缓存，打开页面时不用等网络）。
    static let 登录方式键 = "paperAccountProviders"
    /// Google、GitHub 登录完成后由账户服务器跳回的地址（ASWebAuthenticationSession 截获，不经过系统打开 URL）。
    static let 平台登录回调 = "papervn://paper-account"
}

/// Paper账户的登录方式。顺序与服务器一致：Apple、Google、GitHub。
enum Paper账户登录方式: String, CaseIterable, Identifiable, Codable, Sendable {
    case apple, google, github

    var id: Self { self }

    var 名称: String {
        switch self {
        case .apple: "Apple"
        case .google: "Google"
        case .github: "GitHub"
        }
    }

    var 登录标题: LocalizedStringResource {
        switch self {
        case .apple: "通过Apple登录"
        case .google: "通过Google登录"
        case .github: "通过GitHub登录"
        }
    }
}

/// 登录方式的名称与标志：Apple 用 SF Symbol，Google 用彩色标志，GitHub 用单色标志（随文字颜色）。
/// iOS 的Paper账户页面与 Mac 的设置窗口共用。
struct Paper账户登录方式标签: View {
    let 方式: Paper账户登录方式
    var 标题: Text?

    var body: some View {
        Label {
            标题 ?? Text(verbatim: 方式.名称)
        } icon: {
            Paper账户登录方式标志(方式: 方式)
        }
    }
}

struct Paper账户登录方式标志: View {
    let 方式: Paper账户登录方式

    var body: some View {
        switch 方式 {
        case .apple: Image(systemName: "apple.logo")
        case .google: Image("GoogleIcon").resizable().scaledToFit().frame(width: 17, height: 17)
        case .github: Image("GitHubIcon").resizable().renderingMode(.template).scaledToFit().frame(width: 17, height: 17)
        }
    }
}

/// 一次登录（或删除账户前的重新验证）得到的结果，交给服务器核对：
/// Apple 是 identity token，Google、GitHub 是账户服务器代为完成 OAuth 后给的一次性凭证。都绑定这次的挑战。
struct Paper账户登录凭证 {
    let 方式: Paper账户登录方式
    let challenge: String
    var identityToken: String?
    var authorizationCode: String?
    var ticket: String?
    /// Apple 只在第一次授权时给出名字
    var nickname: String?

    var 内容: [String: Any] {
        var body: [String: Any] = ["provider": 方式.rawValue, "challenge": challenge]
        if let identityToken { body["identityToken"] = identityToken }
        if let authorizationCode { body["authorizationCode"] = authorizationCode }
        if let ticket { body["ticket"] = ticket }
        if let nickname, !nickname.isEmpty { body["nickname"] = String(nickname.prefix(30)) }
        return body
    }
}

nonisolated struct PaperAccount资料: Codable, Equatable, Sendable {
    let id: String
    var nickname: String?
    let createdAt: String
    /// 连接着的登录方式。以前的服务器不返回，那时只有 Apple。
    var providers: [String]?
}

nonisolated struct 云端备份版本: Codable, Identifiable, Hashable, Sendable {
    let version: Int
    let createdAt: Date
    /// 端对端加密的版本没有作品数与原因，它们在密文里。
    let entryCount: Int?
    let reason: String?
    let size: Int
    let encrypted: Bool?

    var id: Int { version }
}

nonisolated struct 云端资料库: Codable, Identifiable, Hashable, Sendable {
    let owner: String
    let versions: [云端备份版本]

    var id: String { owner }
}

nonisolated struct VNDB迁移结果: Codable, Sendable {
    let feedback: Int?
    let todayRecommendations: Int?
    let translations: Int?
}

enum PaperAccount错误: LocalizedError {
    case 未登录
    case 服务(code: String, message: String)
    case 无效响应
    case 需要恢复密钥
    case 登录已过期

    var errorDescription: String? {
        switch self {
        case .未登录: String(localized: "请先登录Paper账户。")
        case .登录已过期: String(localized: "Paper账户登录已过期，请重新登录。")
        case .需要恢复密钥: String(localized: "此账户已打开高级数据保护。输入恢复密钥以在此设备上访问Paper Cloud数据。")
        case let .服务(_, message): message
        case .无效响应: String(localized: "Paper账户暂时不可用。")
        }
    }

    var code: String? {
        if case let .服务(code, _) = self { return code }
        return nil
    }
}

private nonisolated struct PaperAccount凭据: Codable {
    var accessToken: String
    var accessTokenExpiresAt: Date
    var refreshToken: String
    var account: PaperAccount资料
}

private nonisolated struct 令牌响应: Decodable {
    let account: PaperAccount资料
    let accessToken: String
    let accessTokenExpiresAt: Date
    let refreshToken: String
    let created: Bool?
}

private nonisolated struct 错误响应: Decodable {
    struct 内容: Decodable {
        let code: String
        let message: String
        let currentVersion: Int?
    }
    let error: 内容
}

@MainActor
final class PaperAccount账户: ObservableObject {
    static let shared = PaperAccount账户()

    @Published private(set) var 资料: PaperAccount资料?
    @Published private(set) var 云端资料库: [云端资料库] = []
    @Published private(set) var 正在备份 = false
    /// 正在执行 `同步资料库()`（覆盖拉取云端列表、保护迁移与三方合并全流程），供资料库判定是否仍在载入。
    @Published private(set) var 正在同步资料库 = false
    @Published private(set) var 上次备份时间: Date?
    @Published private(set) var 备份错误: String?
    @Published private(set) var 正在登录 = false
    /// 登录前预先取得的挑战。Sign in with Apple 按钮的 nonce 必须同步给出，所以提前准备好。
    @Published private(set) var 登录挑战: String?
    /// 服务器上的高级数据保护设置，没有开启时为 nil。缓存在本机，打开页面时不用等网络。
    @Published private(set) var 高级数据保护设置: 高级数据保护.云端设置?
    @Published private(set) var 保护迁移状态: 保护迁移进度?
    private var 普通上传密钥: (账户ID: String, 密钥: 高级数据保护.资料库密钥)?
    /// 登录已过期：账户资料保留（资料库仍属于这个账户，不会换成VNDB或此设备上的资料库），需要重新登录才能同步。
    @Published private(set) var 登录已过期 = UserDefaults.standard.bool(forKey: PaperAccount配置.登录已过期键)
    /// 服务器提供的登录方式（没有配置 Google 或 GitHub 时不显示它们的按钮）。
    @Published private(set) var 可用登录方式: [Paper账户登录方式] = (UserDefaults.standard.stringArray(forKey: PaperAccount配置.登录方式键) ?? ["apple"])
        .compactMap(Paper账户登录方式.init(rawValue:))

    var isLoggedIn: Bool { 资料 != nil }

    /// 此账户连接着的登录方式，按 Apple、Google、GitHub 的顺序。
    var 已连接登录方式: [Paper账户登录方式] {
        let linked = Set((资料?.providers ?? ["apple"]).compactMap(Paper账户登录方式.init(rawValue:)))
        return Paper账户登录方式.allCases.filter(linked.contains)
    }

    /// 还可以添加的登录方式。
    var 可添加登录方式: [Paper账户登录方式] {
        可用登录方式.filter { !已连接登录方式.contains($0) }
    }
    var 已开启高级数据保护: Bool { 高级数据保护设置 != nil }

    /// 已开启高级数据保护，但此设备的钥匙串里没有对应的资料库密钥（不是受信任设备）。
    var 需要恢复密钥: Bool {
        guard let settings = 高级数据保护设置, let accountID = 资料?.id else { return false }
        return 资料库密钥存储.读取(账户ID: accountID, 密钥ID: settings.keyID)?.keyID != settings.keyID
    }

    /// Today 推荐页面沿用 VNDB账户 的形式：用户ID 是账户 ID（服务器以令牌为准，不信任它），用户名是昵称。
    var Today账户: VNDB账户? {
        资料.map { VNDB账户(userID: $0.id, username: $0.nickname ?? String(localized: "未设置昵称"), 已登录: true) }
    }

    private let 凭据存储 = 钥匙串凭据存储<PaperAccount凭据>(service: "com.jizpaper.PaperVN.paper-account")
    private var 凭据: PaperAccount凭据?
    /// 启动时钥匙串读不出来（不是没有登录）：之后用到令牌时再读一次。
    private var 凭据待读取 = false
    /// 新令牌没能存进钥匙串：服务器已经换了令牌，钥匙串里的旧令牌下次启动时会被当成过期，之后用到令牌时再存一次。
    private var 凭据待保存 = false
    private var 刷新任务: Task<PaperAccount凭据, Error>?
    private var 备份任务: Task<Void, Never>?
    private var 同步任务: Task<Void, Never>?
    private var 保护迁移重试任务: Task<Void, Never>?
    private var 待备份原因: 资料库更改原因?
    private let 设备验证 = PaperAccount设备验证()
    private var 正在更改保护 = false

    struct 保护迁移进度: Decodable {
        let pendingSnapshots: Int
        let pendingHistoryMonths: Int
        let offsitePending: Bool
        let offsiteVerified: Bool
    }

    private static func 保护缓存键(_ accountID: String) -> String {
        "\(PaperAccount配置.高级数据保护键).\(accountID)"
    }

    private init() {
        do {
            凭据 = try 凭据存储.read()
        } catch {
            凭据待读取 = true
        }
        // 钥匙串暂时读不出来时用资料副本：否则资料库会被当成没有登录 Paper账户，换成VNDB名下的旧资料库
        资料 = 凭据?.account ?? (凭据待读取 ? Self.读取资料副本() : nil)
        if let account = 凭据?.account, let data = try? JSONEncoder().encode(account) {
            UserDefaults.standard.set(data, forKey: PaperAccount配置.资料副本键)
        }
        上次备份时间 = UserDefaults.standard.object(forKey: "paperAccountLastBackup") as? Date
        if let accountID = 资料?.id {
            高级数据保护设置 = (UserDefaults.standard.data(forKey: Self.保护缓存键(accountID))
                ?? UserDefaults.standard.data(forKey: PaperAccount配置.高级数据保护键))
                .flatMap { try? JSONDecoder().decode(高级数据保护.云端设置.self, from: $0) }
            if let settings = 高级数据保护设置, let data = try? JSONEncoder().encode(settings) {
                UserDefaults.standard.set(data, forKey: Self.保护缓存键(accountID))
            }
        }
        UserDefaults.standard.removeObject(forKey: PaperAccount配置.高级数据保护键)
    }

    /// Paper Cloud 开关：开启后资料库与最近更改自动上传，并与其他设备同步。
    var 自动备份: Bool {
        get { UserDefaults.standard.object(forKey: PaperAccount配置.自动备份键) as? Bool ?? true }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: PaperAccount配置.自动备份键)
            if newValue { Task { await 同步资料库() } }
        }
    }

    // MARK: 登录

    /// 准备 Sign in with Apple 的 nonce。挑战 5 分钟内有效，按钮出现时和每次登录失败后重新获取。
    func 准备登录() async {
        登录挑战 = try? await 获取挑战()
        await 刷新登录方式()
    }

    /// 取得服务器提供的登录方式。
    func 刷新登录方式() async {
        struct 响应: Decodable { let providers: [String] }
        guard let response = try? await 发送(响应.self, 路径: "providers", 方法: "GET") else { return }
        let providers = response.providers.compactMap(Paper账户登录方式.init(rawValue:))
        guard !providers.isEmpty else { return }
        if providers != 可用登录方式 { 可用登录方式 = providers }
        UserDefaults.standard.set(providers.map(\.rawValue), forKey: PaperAccount配置.登录方式键)
    }

    /// 登录取消（关掉了登录面板或网页）时不显示错误。
    static func 是取消(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if (error as? ASAuthorizationError)?.code == .canceled { return true }
        if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return true }
        return false
    }

    /// 通过某个平台登录一次，得到交给服务器的凭证。
    /// Apple 用系统的登录面板；Google、GitHub 在网页里登录，由账户服务器代为完成 OAuth，回到 App 时带着一次性凭证。
    /// `挑战`：Apple 登录时可以用预先准备好的挑战（按钮出现时取得），其余情况每次重新获取。
    func 取得凭证(
        _ 方式: Paper账户登录方式,
        请求名字: Bool = false,
        挑战 prepared: String? = nil,
        authorizationController: AuthorizationController,
        webAuthenticationSession: WebAuthenticationSession
    ) async throws -> Paper账户登录凭证 {
        let challenge: String
        if let prepared { challenge = prepared } else { challenge = try await 获取挑战() }
        switch 方式 {
        case .apple:
            let request = ASAuthorizationAppleIDProvider().createRequest()
            if 请求名字 { request.requestedScopes = [.fullName] }
            request.nonce = Self.nonce(challenge)
            guard case let .appleID(credential) = try await authorizationController.performRequest(request),
                  let identityToken = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else {
                throw PaperAccount错误.无效响应
            }
            return Paper账户登录凭证(
                方式: .apple,
                challenge: challenge,
                identityToken: identityToken,
                authorizationCode: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) },
                nickname: credential.fullName.map { PersonNameComponentsFormatter.localizedString(from: $0, style: .default) }
            )
        case .google, .github:
            let state = UUID().uuidString
            var components = URLComponents(url: PaperAccount配置.地址.appending(path: "sign-in/\(方式.rawValue)/start"), resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "nonce", value: Self.nonce(challenge)),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "return", value: PaperAccount配置.平台登录回调),
            ]
            guard let url = components.url, let scheme = URL(string: PaperAccount配置.平台登录回调)?.scheme else { throw PaperAccount错误.无效响应 }
            let callback = try await webAuthenticationSession.authenticate(
                using: url,
                callback: .customScheme(scheme),
                preferredBrowserSession: .shared,
                additionalHeaderFields: [:]
            )
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
            guard value("state") == state else { throw PaperAccount错误.无效响应 }
            switch value("error") {
            case nil: break
            case "canceled": throw CancellationError()
            case "unavailable": throw PaperAccount错误.服务(code: "provider_unavailable", message: String(localized: "暂时无法连接\(方式.名称)。"))
            default: throw PaperAccount错误.服务(code: "provider_denied", message: String(localized: "\(方式.名称)登录无效，请重试。"))
            }
            guard let ticket = value("ticket") else { throw PaperAccount错误.无效响应 }
            return Paper账户登录凭证(方式: 方式, challenge: challenge, ticket: ticket)
        }
    }

    /// Sign in with Apple 请求的 nonce：挑战的 SHA256。服务器用同样的方法核对。
    static func nonce(_ challenge: String) -> String {
        SHA256.hash(data: Data(challenge.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 登录按钮点按时同步调用：已经在登录时返回 false。
    /// 登录要先联网取挑战，按钮在这期间还没停用，连点会发起好几次登录，所以在开始异步任务之前就占住。
    func 开始登录() -> Bool {
        guard !正在登录 else { return false }
        正在登录 = true
        return true
    }

    /// 通过某个平台登录。首次登录即创建账户；登录后自动迁移以前用VNDB提交的内容，并备份资料库。
    /// 先调用 `开始登录()`；没有调用时这里补上。
    func 登录(
        _ 方式: Paper账户登录方式,
        vndbToken: String,
        authorizationController: AuthorizationController,
        webAuthenticationSession: WebAuthenticationSession
    ) async throws {
        正在登录 = true
        defer { 正在登录 = false }
        // 预先准备的挑战只给 Apple 用（按钮出现时取得）；用过即作废
        if 方式 == .apple, 登录挑战 == nil { 登录挑战 = try? await 获取挑战() }
        let prepared = 方式 == .apple ? 登录挑战 : nil
        if 方式 == .apple { 登录挑战 = nil }
        let credential = try await 取得凭证(
            方式, 请求名字: true, 挑战: prepared,
            authorizationController: authorizationController, webAuthenticationSession: webAuthenticationSession
        )
        var body = credential.内容

        let keyID = await 设备验证.可用密钥(获取挑战: { try await self.获取挑战() }, 登记: { try await self.登记设备($0, $1, $2) })
        if let keyID { body["keyID"] = keyID }
        let data = try JSONSerialization.data(withJSONObject: body)
        let response: 令牌响应
        do {
            response = try await 发送(令牌响应.self, 路径: "sign-in", 方法: "POST", 内容: data, 断言密钥: keyID)
        } catch let error as PaperAccount错误 where error.code?.hasPrefix("app_attest") == true && keyID != nil {
            // 服务器不认识这个密钥，或者这次没能生成断言：废弃密钥，这次不带设备验证登录，下次登录时重新登记
            await 设备验证.废弃()
            body["keyID"] = nil
            response = try await 发送(令牌响应.self, 路径: "sign-in", 方法: "POST", 内容: try JSONSerialization.data(withJSONObject: body))
        }
        保存凭据(PaperAccount凭据(
            accessToken: response.accessToken,
            accessTokenExpiresAt: response.accessTokenExpiresAt,
            refreshToken: response.refreshToken,
            account: response.account
        ))
        if !vndbToken.isEmpty { await 迁移VNDB(token: vndbToken) }
        await 关联设备()
        await 刷新云端资料库()
        // 登录后资料库改属 Paper Account（由 资料库身份 搬过去），随后同步
    }

    private static func 读取资料副本() -> PaperAccount资料? {
        UserDefaults.standard.data(forKey: PaperAccount配置.资料副本键).flatMap { try? JSONDecoder().decode(PaperAccount资料.self, from: $0) }
    }

    /// 刷新令牌被服务器拒绝（过期、设备验证失效）：保留账户资料，资料库仍属于这个账户，等用户重新登录。
    /// 以前在这里直接清除登录，资料库会悄悄换成VNDB名下很久以前的资料库，同步时把之后的修改都当成“其他平台上的更改”。
    private func 标记登录已过期() {
        登录已过期 = true
        UserDefaults.standard.set(true, forKey: PaperAccount配置.登录已过期键)
        备份任务?.cancel()
        备份错误 = PaperAccount错误.登录已过期.localizedDescription
    }

    func 退出登录() async {
        普通上传密钥 = nil
        保护迁移重试任务?.cancel()
        保护迁移重试任务 = nil
        if let refreshToken = 凭据?.refreshToken,
           let data = try? JSONSerialization.data(withJSONObject: ["refreshToken": refreshToken]) {
            _ = try? await 发送(空响应.self, 路径: "sign-out", 方法: "POST", 内容: data)
        }
        清除本机凭据()
    }

    private func 清除本机凭据() {
        凭据存储.delete()
        凭据 = nil
        凭据待读取 = false
        凭据待保存 = false
        资料 = nil
        登录已过期 = false
        UserDefaults.standard.removeObject(forKey: PaperAccount配置.登录已过期键)
        UserDefaults.standard.removeObject(forKey: PaperAccount配置.资料副本键)
        云端资料库 = []
        备份任务?.cancel()
        UserDefaults.standard.removeObject(forKey: "paperAccountLastBackup")
        上次备份时间 = nil
        更新高级数据保护设置(nil)
        保护迁移状态 = nil
        游玩路径中心.shared.清除()
        PotatoVN连接.shared.断开连接()
    }

    func 修改昵称(_ nickname: String) async throws {
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = try JSONSerialization.data(withJSONObject: ["nickname": value.isEmpty ? NSNull() as Any : value as Any])
        struct 响应: Decodable { let account: PaperAccount资料 }
        let response = try await 发送(响应.self, 路径: "me", 方法: "PATCH", 内容: data, 需要登录: true)
        if var credentials = 凭据 {
            credentials.account = response.account
            保存凭据(credentials)
        }
    }

    /// 添加登录方式：再通过这个平台登录一次，之后用它也能登录此账户。
    func 添加登录方式(_ credential: Paper账户登录凭证) async throws {
        var body = credential.内容
        body["nickname"] = nil
        let data = try JSONSerialization.data(withJSONObject: body)
        try await 更新账户资料(路径: "me/identities", 方法: "POST", 内容: data)
    }

    /// 移除登录方式。至少要留一个，移除最后一个请删除账户。
    func 移除登录方式(_ 方式: Paper账户登录方式) async throws {
        try await 更新账户资料(路径: "me/identities/\(方式.rawValue)", 方法: "DELETE", 内容: nil)
    }

    private func 更新账户资料(路径 path: String, 方法 method: String, 内容 data: Data?) async throws {
        struct 响应: Decodable { let account: PaperAccount资料 }
        let keyID = await 设备验证.已登记密钥()
        let response = try await 发送(响应.self, 路径: path, 方法: method, 内容: data, 需要登录: true, 断言密钥: keyID)
        if var credentials = 凭据 {
            credentials.account = response.account
            保存凭据(credentials)
        }
    }

    /// 注销：通过任一连接着的登录方式重新验证后，服务器删除此账户在 PaperVN 服务器上的全部数据。
    func 注销(_ credential: Paper账户登录凭证) async throws {
        var body = credential.内容
        body["nickname"] = nil
        body["authorizationCode"] = nil
        let data = try JSONSerialization.data(withJSONObject: body)
        let keyID = await 设备验证.已登记密钥()
        _ = try await 发送(空响应.self, 路径: "me", 方法: "DELETE", 内容: data, 需要登录: true, 断言密钥: keyID)
        if let accountID = 资料?.id { 资料库密钥存储.删除(账户ID: accountID) }
        清除本机凭据()
        UserDefaults.standard.removeObject(forKey: "paperAccountMigratedVNDB")
    }

    // MARK: 迁移

    /// 把以前用VNDB登录时提交的反馈、Today推荐与翻译转到 Paper Account。VNDB Token 只用来让服务器验证身份，不会保存。
    @discardableResult
    func 迁移VNDB(token: String) async -> VNDB迁移结果? {
        guard isLoggedIn, !token.isEmpty, let accountID = 资料?.id else { return nil }
        // 同一个账户与同一个VNDB Token只迁移一次
        let marker = "\(accountID):\(Self.nonce(token).prefix(16))"
        guard UserDefaults.standard.string(forKey: "paperAccountMigratedVNDB") != marker else { return nil }
        struct 响应: Decodable {
            let account: PaperAccount资料
            let migrated: VNDB迁移结果
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["vndbToken": token]),
              let response = try? await 发送(响应.self, 路径: "migrations/vndb", 方法: "POST", 内容: data, 需要登录: true) else { return nil }
        UserDefaults.standard.set(marker, forKey: "paperAccountMigratedVNDB")
        if var credentials = 凭据 {
            credentials.account = response.account
            保存凭据(credentials)
        }
        return response.migrated
    }

    // MARK: 高级数据保护

    private func 更新高级数据保护设置(_ settings: 高级数据保护.云端设置?) {
        if 高级数据保护设置 != settings { 高级数据保护设置 = settings }
        guard let accountID = 资料?.id else { return }
        if let settings, let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.保护缓存键(accountID))
        } else {
            UserDefaults.standard.removeObject(forKey: Self.保护缓存键(accountID))
        }
    }

    /// 服务器只能报告状态，不能撤销本机或iCloud钥匙串中已经接受的保护承诺。
    private func 接受高级数据保护设置(_ settings: 高级数据保护.云端设置?) throws {
        guard let accountID = 资料?.id else { throw PaperAccount错误.未登录 }
        let commitment = try 资料库密钥存储.读取承诺(账户ID: accountID)
        try commitment?.校验(settings)
        if commitment == nil { try 高级数据保护.保护承诺(keyID: 高级数据保护设置?.keyID).校验(settings) }
        // 旧版关闭保护后会保留旧密钥，因此不能仅凭密钥仍存在就判定保护仍开启。
        // 迁移已有的本机设置和新版钥匙串承诺；服务器响应不能撤销这两种已知状态。
        if let settings, commitment?.keyID != settings.keyID {
            try 资料库密钥存储.存储承诺(.init(keyID: settings.keyID), 账户ID: accountID)
        }
        更新高级数据保护设置(settings)
    }

    /// 用刚确认过的恢复密钥开启高级数据保护：生成新的资料库密钥存进 iCloud 钥匙串，再把用恢复密钥加密的一份交给服务器，
    /// 随后的同步原地迁移以前的版本并上传密文。
    func 开启高级数据保护(恢复密钥 recoveryKey: String, 验证 credential: Paper账户登录凭证? = nil) async throws {
        guard let accountID = 资料?.id else { throw PaperAccount错误.未登录 }
        guard !正在更改保护 else { throw PaperAccount错误.无效响应 }
        正在更改保护 = true
        defer { 正在更改保护 = false }
        if let 同步任务 { await 同步任务.value; self.同步任务 = nil }
        try await 刷新云端资料库(抛出错误: true)
        // 更新恢复材料沿用现有数据密钥；重新开启时另造密钥，关闭时交给过服务器的旧密钥不再使用。
        let key = try 当前资料库密钥() ?? 高级数据保护.生成密钥()
        if 高级数据保护设置 == nil { try 资料库密钥存储.存储承诺(.init(keyID: nil), 账户ID: accountID) }
        let settings = try 高级数据保护.包装(key, 恢复密钥: recoveryKey, 账户ID: accountID)
        // 先存进钥匙串：服务器设置成功而本机没有密钥的话，这台设备就解不开自己的资料库了
        try 资料库密钥存储.存储(key, 账户ID: accountID)
        try await 更改高级数据保护(settings, 验证: credential)
        正在更改保护 = false
        // 恢复材料已确认后结束设置；迁移在后台继续，失败不会要求用户重新生成恢复码。
        Task { await 同步资料库(仅迁移: !自动备份) }
    }

    /// 在不是受信任设备的设备上用恢复密钥取回资料库密钥。
    func 输入恢复密钥(_ recoveryKey: String) async throws {
        guard let accountID = 资料?.id else { throw PaperAccount错误.未登录 }
        struct 响应: Decodable { let advancedDataProtection: 高级数据保护.云端设置? }
        let response = try await 发送(响应.self, 路径: "libraries", 方法: "GET", 需要登录: true)
        guard let settings = response.advancedDataProtection else { throw 高级数据保护.错误.保护设置不一致 }
        let key = try 高级数据保护.解包(settings, 恢复密钥: recoveryKey, 账户ID: accountID)
        try 资料库密钥存储.存储(key, 账户ID: accountID)
        try 资料库密钥存储.存储承诺(.init(keyID: key.keyID), 账户ID: accountID)
        更新高级数据保护设置(settings)
        objectWillChange.send()
        await 同步资料库()
    }

    private func 更改高级数据保护(_ settings: 高级数据保护.云端设置, 验证 credential: Paper账户登录凭证?) async throws {
        guard let accountID = 资料?.id else { throw PaperAccount错误.未登录 }
        struct 响应: Decodable { let advancedDataProtection: 高级数据保护.云端设置? }
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any] ?? [:]
        object["reauthentication"] = credential?.内容
        object["expectedKeyID"] = 高级数据保护设置?.keyID as Any? ?? NSNull()
        let body = try JSONSerialization.data(withJSONObject: object)
        let response = try await 发送(
            响应.self, 路径: "advanced-data-protection", 方法: "PUT", 内容: body,
            需要登录: true, 断言密钥: await 设备验证.已登记密钥()
        )
        guard response.advancedDataProtection == settings else { throw 高级数据保护.错误.保护设置不一致 }
        try 资料库密钥存储.存储承诺(.init(keyID: settings.keyID), 账户ID: accountID)
        更新高级数据保护设置(response.advancedDataProtection)
        保护迁移状态 = nil
    }

    /// 当前用来加解密的资料库密钥。开启了高级数据保护而此设备没有对应的密钥时抛出 需要恢复密钥。
    private func 当前资料库密钥() throws -> 高级数据保护.资料库密钥? {
        try 接受高级数据保护设置(高级数据保护设置)
        guard let settings = 高级数据保护设置 else { return nil }
        guard let accountID = 资料?.id, let key = try 资料库密钥存储.严格读取(账户ID: accountID, 密钥ID: settings.keyID), key.keyID == settings.keyID else {
            throw PaperAccount错误.需要恢复密钥
        }
        return key
    }

    /// 关闭时必须在受信任设备重新验证身份。服务器先转换全部旧版本与历史，再撤销保护设置。
    func 关闭高级数据保护(验证 credential: Paper账户登录凭证) async throws {
        guard let accountID = 资料?.id else { throw PaperAccount错误.未登录 }
        guard !正在更改保护, let key = try 当前资料库密钥() else { throw PaperAccount错误.需要恢复密钥 }
        正在更改保护 = true
        defer { 正在更改保护 = false }
        if let 同步任务 { await 同步任务.value; self.同步任务 = nil }
        struct 响应: Decodable { let advancedDataProtection: 高级数据保护.云端设置? }
        let body = try JSONSerialization.data(withJSONObject: [
            "reauthentication": credential.内容, "expectedKeyID": key.keyID, "libraryKey": key.key.base64EncodedString(),
        ])
        let response = try await 发送(响应.self, 路径: "advanced-data-protection", 方法: "DELETE", 内容: body,
                                  需要登录: true, 断言密钥: await 设备验证.已登记密钥())
        guard response.advancedDataProtection == nil, 资料?.id == accountID else { throw 高级数据保护.错误.保护设置不一致 }
        // 同步到其他受信任设备的明确撤销记录。普通的服务器nil响应不能代替这一操作。
        try 资料库密钥存储.存储承诺(.init(keyID: nil), 账户ID: accountID)
        更新高级数据保护设置(nil)
        保护迁移状态 = nil
        保护迁移重试任务?.cancel()
        保护迁移重试任务 = nil
        普通上传密钥 = nil
        正在更改保护 = false
        await 刷新云端资料库()
        Task { await 同步资料库() }
    }

    private func 加密上传内容(_ plaintext: Data, 密钥 key: 高级数据保护.资料库密钥?, 所有者 owner: String) async throws -> Data {
        try 本地数据加密.检查可用()
        guard let accountID = 资料?.id else { throw PaperAccount错误.未登录 }
        if let key { return try 高级数据保护.加密(plaintext, 密钥: key, 账户ID: accountID, 所有者: owner) }
        try 接受高级数据保护设置(nil)
        let uploadKey: 高级数据保护.资料库密钥
        if let cached = 普通上传密钥, cached.账户ID == accountID {
            uploadKey = cached.密钥
        } else {
            uploadKey = try await 发送(高级数据保护.资料库密钥.self, 路径: "library-upload-key", 方法: "POST", 需要登录: true)
            guard uploadKey.key.count == 32, uploadKey.keyID.count == 16,
                  资料?.id == accountID, 高级数据保护设置 == nil else { throw 高级数据保护.错误.保护设置不一致 }
            普通上传密钥 = (accountID, uploadKey)
        }
        return try 普通数据保护.加密(plaintext, 密钥: uploadKey, 账户ID: accountID, 所有者: owner)
    }

    // MARK: 云端备份

    /// 在客户端逐项加密所有云端旧副本，包括当前设备没有打开的资料库与历史月份。
    /// 保留快照版本；替换前验证本机可解密，服务端用内容摘要/版本拒绝并发覆盖。
    @discardableResult
    private func 迁移保护副本() async throws -> Bool {
        guard 高级数据保护设置 != nil, let accountID = 资料?.id else { return true }
        guard let key = try 当前资料库密钥() else { return true }
        保护迁移状态 = try await 发送(保护迁移进度.self, 路径: "advanced-data-protection/status", 方法: "GET", 需要登录: true)
        if let progress = 保护迁移状态, progress.pendingSnapshots == 0, progress.pendingHistoryMonths == 0 { return true }
        try await 刷新云端资料库(抛出错误: true)
        let libraries = 云端资料库
        var remaining = 24
        func 检查账户() throws {
            guard 资料?.id == accountID, 高级数据保护设置?.keyID == key.keyID else { throw CancellationError() }
            try Task.checkCancellation()
        }
        migration: for library in libraries {
            for version in library.versions where version.encrypted != true {
                guard remaining > 0 else { break migration }
                try 检查账户()
                let path = "libraries/\(library.owner)/versions/\(version.version)"
                let old = try await 原始请求(路径: path, 方法: "GET", 需要登录: true, 额外头: ["X-PaperVN-Accepts-Encrypted": "1"])
                let plaintext = try 高级数据保护.是密文(old)
                    ? 高级数据保护.解密(old, 密钥: key, 账户ID: accountID, 所有者: library.owner) : old
                let sealed = try 高级数据保护.加密(plaintext, 密钥: key, 账户ID: accountID, 所有者: library.owner)
                guard try 高级数据保护.解密(sealed, 密钥: key, 账户ID: accountID, 所有者: library.owner) == plaintext else {
                    throw 高级数据保护.错误.数据无效
                }
                try 检查账户()
                _ = try await 发送(空响应.self, 路径: path + "/encryption", 方法: "PUT", 内容: sealed,
                    内容类型: "application/octet-stream", 需要登录: true, 断言密钥: await 设备验证.已登记密钥(),
                    额外头: ["If-Match": SHA256.hash(data: old).map { String(format: "%02x", $0) }.joined(), "X-PaperVN-Library-Key": key.keyID])
                remaining -= 1
            }
            struct 列表: Decodable { let months: [历史月份信息] }
            let months = try await 发送(列表.self, 路径: "libraries/\(library.owner)/history", 方法: "GET", 需要登录: true).months
            for month in months where !month.encrypted {
                guard remaining > 0 else { break migration }
                try 检查账户()
                let path = "libraries/\(library.owner)/history/\(month.month)"
                let old = try await 原始请求(路径: path, 方法: "GET", 需要登录: true)
                let owner = "\(library.owner)/history/\(month.month)"
                let plaintext = try 高级数据保护.是密文(old) ? 高级数据保护.解密(old, 密钥: key, 账户ID: accountID, 所有者: owner) : old
                let sealed = try 高级数据保护.加密(plaintext, 密钥: key, 账户ID: accountID, 所有者: owner)
                guard try 高级数据保护.解密(sealed, 密钥: key, 账户ID: accountID, 所有者: owner) == plaintext else {
                    throw 高级数据保护.错误.数据无效
                }
                try 检查账户()
                _ = try await 发送(空响应.self, 路径: path, 方法: "PUT", 内容: sealed,
                    内容类型: "application/octet-stream", 需要登录: true, 断言密钥: await 设备验证.已登记密钥(),
                    额外头: ["If-Match": String(month.version), "X-PaperVN-Library-Key": key.keyID])
                remaining -= 1
            }
        }
        try 检查账户()
        保护迁移状态 = try await 发送(保护迁移进度.self, 路径: "advanced-data-protection/status", 方法: "GET", 需要登录: true)
        try await 刷新云端资料库(抛出错误: true)
        let complete = 保护迁移状态?.pendingSnapshots == 0 && 保护迁移状态?.pendingHistoryMonths == 0
        if !complete { 安排保护迁移重试() }
        return complete
    }

    private func 安排保护迁移重试() {
        let accountID = 资料?.id
        保护迁移重试任务?.cancel()
        保护迁移重试任务 = Task { [weak self] in
            try? await Task.sleep(for: .seconds(65))
            guard !Task.isCancelled, let self, self.资料?.id == accountID else { return }
            await self.同步资料库(仅迁移: !self.自动备份)
        }
    }

    func 刷新云端资料库() async {
        try? await 刷新云端资料库(抛出错误: false)
    }

    private func 刷新云端资料库(抛出错误: Bool) async throws {
        guard isLoggedIn else { return }
        struct 响应: Decodable {
            let libraries: [云端资料库]
            let advancedDataProtection: 高级数据保护.云端设置?
        }
        do {
            let response = try await 发送(响应.self, 路径: "libraries", 方法: "GET", 需要登录: true)
            try 接受高级数据保护设置(response.advancedDataProtection)
            云端资料库 = response.libraries
        } catch {
            备份错误 = error.localizedDescription
            if 抛出错误 { throw error }
        }
    }

    /// 资料库每次有更改后调用：30秒内的多次更改合成一次同步，云端每个资料库保留最近10份。
    func 安排备份(原因 reason: 资料库更改原因?, 延迟: Duration = .seconds(30)) {
        guard isLoggedIn, 自动备份 else { return }
        // 合并云端的更改本身不需要再触发一次同步
        if reason == .云端同步 { return }
        if let reason { 待备份原因 = reason }
        备份任务?.cancel()
        备份任务 = Task { [weak self] in
            try? await Task.sleep(for: 延迟)
            guard !Task.isCancelled, let self else { return }
            await self.同步资料库()
        }
    }

    /// 与 Paper Account 同步资料库：先取回其他设备的更改与本机三方合并，再把结果上传。
    /// 资料库属于 Paper Account 时（只登录了 Paper Account 也可以），这就是资料库唯一的同步来源。
    func 同步资料库(仅迁移: Bool = false) async {
        guard !正在更改保护 else { return }
        guard isLoggedIn, 自动备份 || 仅迁移 else { return }
        guard !登录已过期 else {
            备份错误 = PaperAccount错误.登录已过期.localizedDescription
            return
        }
        if let 同步任务 {
            await 同步任务.value
            return
        }
        正在同步资料库 = true
        defer { 正在同步资料库 = false }
        let task = 资料库同步请求.任务 { [weak self] in
            guard let self else { return }
            do {
                try await self.刷新云端资料库(抛出错误: true)
                guard try await self.迁移保护副本() else { return }
                if 仅迁移 { self.备份错误 = nil; return }
                try await self.执行同步()
                try await self.同步更改历史()
                try 本地数据加密.检查可用()
                try await self.迁移保护副本()
                self.备份错误 = nil
            } catch {
                self.备份错误 = error.localizedDescription
                if let error = error as? PaperAccount错误, ["rate_limited", "version_conflict"].contains(error.code) {
                    self.安排保护迁移重试()
                }
            }
        }
        同步任务 = task
        await task.value
        同步任务 = nil
    }

    private func 执行同步() async throws {
        await 本地资料库.shared.等待载入()
        try 本地数据加密.检查可用()
        guard isLoggedIn, let owner = 本地资料库.shared.所有者, 本地资料库.shared.可写入,
              owner.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil else { return }
        正在备份 = true
        defer { 正在备份 = false }
        资料库更改记录.shared.立即写入()
        await 还原收集造成的修改时间(owner: owner)

        // 其他设备同时在上传时，取回对方的版本重新合并，最多重试三次
        for _ in 0..<3 {
            guard 本地资料库.shared.所有者 == owner else { return }
            try await 刷新云端资料库(抛出错误: true)
            let libraryKey = try 当前资料库密钥()
            var state = PaperAccount资料库同步状态.读取(owner) ?? PaperAccount资料库同步状态()
            try 本地数据加密.检查可用()
            if let latest = 云端资料库.first(where: { $0.owner == owner })?.versions.last?.version, latest != state.版本 {
                let remote = try await 下载(owner: owner, 版本: latest)
                guard 本地资料库.shared.所有者 == owner else { return }
                let local = 本地资料库.shared.条目
                let merged = Self.合并(基准: state.版本 == nil ? nil : state.条目, 本机: local, 云端: remote.entries)
                await 资料库更改记录.shared.合并云端(
                    merged, 同步状态: local.isEmpty ? remote.sync : nil,
                    云端更改: remote.changes, 基准更改ID: Set(state.更改ID ?? [])
                )
                state = PaperAccount资料库同步状态(
                    版本: latest, 条目: remote.entries, 更改ID: remote.changes?.map(\.id),
                    密钥ID: 云端资料库.first(where: { $0.owner == owner })?.versions.last?.encrypted == true ? libraryKey?.keyID : nil
                )
                state.保存(owner)
            }

            let current = 本地资料库.shared.条目
            let changes = 资料库更改记录.shared.全部更改
            let unchanged = state.版本 != nil && 资料库差异项.比较(之前: state.条目, 之后: current).isEmpty
                && Set(state.条目.map(\.id)) == Set(current.map(\.id))
                // 收集记录与修改时间不算更改，但改了也要上传
                && Self.收集与修改时间相同(state.条目, current)
                && state.更改ID == changes.map(\.id)
                // 开启或关闭高级数据保护后，云端还是另一种加密方式的版本，要重新上传
                && state.密钥ID == libraryKey?.keyID
            if unchanged { return }

            let reason = 待备份原因
            let snapshot = 资料库快照(
                owner: owner, createdAt: .now, reason: reason?.标题, appVersion: 资料库快照.当前App版本,
                entries: current, sync: 同步状态存储.读取(owner: owner), changes: changes
            )
            let json = try 资料库快照.编码器().encode(snapshot)
            guard let compressed = try? (json as NSData).compressed(using: .zlib) as Data else { throw PaperAccount错误.无效响应 }
            let body = try await 加密上传内容(compressed, 密钥: libraryKey, 所有者: owner)
            do {
                let version = try await 上传(body, owner: owner, 版本: state.版本.map(String.init) ?? "*", 密钥ID: libraryKey?.keyID)
                待备份原因 = nil
                PaperAccount资料库同步状态(版本: version, 条目: current, 更改ID: changes.map(\.id), 密钥ID: libraryKey?.keyID).保存(owner)
                上次备份时间 = .now
                UserDefaults.standard.set(上次备份时间, forKey: "paperAccountLastBackup")
                return
            } catch let error as PaperAccount错误 where ["version_conflict", "advanced_data_protection_enabled", "advanced_data_protection_key_changed"].contains(error.code) {
                // 其他设备刚开启或关闭了高级数据保护：下一轮重新取得设置
                continue
            }
        }
    }

    /// 旧版只改了收集记录时也会更新修改时间，作品因此排到“按最近更改”的最上面。
    /// 每个资料库只做一次：按云端保留的版本与最近更改找出用户最后一次真正更改时的修改时间，改回去。
    private func 还原收集造成的修改时间(owner: String) async {
        let key = "cyberHamsterMode.restoredModifiedDates.\(owner)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        var snapshots: [[本地资料库条目]] = []
        do {
            try await 刷新云端资料库(抛出错误: true)
            let versions = 云端资料库.first { $0.owner == owner }?.versions ?? []
            for version in versions.reversed() {
                snapshots.append(try await 下载(owner: owner, 版本: version.version).entries)
            }
        } catch PaperAccount错误.需要恢复密钥 {
            // 读不出云端版本时只按最近更改还原
        } catch {
            // 网络等问题，下次同步再试
            return
        }
        guard 本地资料库.shared.所有者 == owner, 本地资料库.shared.可写入 else { return }
        let dates = Self.还原修改时间(本机: 本地资料库.shared.条目, 云端版本: snapshots, 最近更改: 资料库更改记录.shared.更改)
        本地资料库.shared.还原修改时间(dates)
        UserDefaults.standard.set(true, forKey: key)
    }

    /// `云端版本`、`最近更改` 都是最新的在前。往前找用户记录（状态、评分、进度、日期、备注）一直没变的版本，
    /// 取其中最早的修改时间；最近更改里这部作品最后一次更改之后的修改时间也算。只会改早，不会改晚。
    /// 视觉小说的修改时间每次都按VNDB上的重新读取，不在这里改。
    static func 还原修改时间(本机 entries: [本地资料库条目], 云端版本 versions: [[本地资料库条目]], 最近更改 changes: [资料库更改]) -> [String: Date] {
        let indexed = versions.map { Dictionary($0.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
        var result: [String: Date] = [:]
        for entry in entries where entry.类型 != .visualNovel {
            guard let current = entry.修改时间 else { continue }
            var best = current
            for version in indexed {
                guard let old = version[entry.id], 资料库差异项.用户记录相同(old, entry) else { break }
                if let time = old.修改时间 { best = min(best, time) }
            }
            if let change = changes.first(where: { $0.差异.contains { $0.id == entry.id } }),
               let item = change.差异.first(where: { $0.id == entry.id }),
               let after = item.之后, 资料库差异项.用户记录相同(after, entry) {
                best = min(best, after.修改时间 ?? change.时间)
            }
            if best < current { result[entry.id] = best }
        }
        return result
    }

    /// 每部作品的收集记录与修改时间是否都一样。`资料库差异项.比较` 不看这两项。
    static func 收集与修改时间相同(_ a: [本地资料库条目], _ b: [本地资料库条目]) -> Bool {
        let old = Dictionary(a.map { ($0.id, ($0.持有, $0.修改时间)) }, uniquingKeysWith: { first, _ in first })
        return b.allSatisfy { entry in
            guard let value = old[entry.id] else { return false }
            return value.0 == entry.持有 && value.1 == entry.修改时间
        }
    }

    /// 三方合并：只有一边改过的作品取改过的一边；两边都改过时取修改时间较新的。
    /// 第一次同步没有基准时取并集，不会因此删除任何作品。
    /// 赛博仓鼠模式的收集记录不算更改、不更新修改时间，所以单独合并：只有一边改过取改过的一边，两边都改过时跟随选中的那一边。
    static func 合并(基准 base: [本地资料库条目]?, 本机 local: [本地资料库条目], 云端 remote: [本地资料库条目]) -> [本地资料库条目] {
        func index(_ entries: [本地资料库条目]) -> [String: 本地资料库条目] {
            Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        func same(_ a: 本地资料库条目?, _ b: 本地资料库条目?) -> Bool {
            switch (a, b) {
            case (nil, nil): true
            case let (a?, b?): 资料库差异项.用户记录相同(a, b)
            default: false
            }
        }
        let b = base.map(index)
        let l = index(local)
        let r = index(remote)
        var result: [本地资料库条目] = []
        for key in Set(l.keys).union(r.keys).union(b?.keys ?? [:].keys) {
            let mine = l[key], theirs = r[key]
            let chosen: 本地资料库条目?
            if same(mine, theirs) {
                chosen = mine ?? theirs
            } else if let b {
                if same(mine, b[key]) {
                    chosen = theirs
                } else if same(theirs, b[key]) {
                    chosen = mine
                } else if let mine, let theirs {
                    chosen = (theirs.修改时间 ?? .distantPast) > (mine.修改时间 ?? .distantPast) ? theirs : mine
                } else {
                    // 一边删除、一边修改：保留修改
                    chosen = mine ?? theirs
                }
            } else if let mine, let theirs {
                chosen = (theirs.修改时间 ?? .distantPast) > (mine.修改时间 ?? .distantPast) ? theirs : mine
            } else {
                chosen = mine ?? theirs
            }
            if var chosen {
                if let mine, let theirs, mine.持有 != theirs.持有 {
                    if let old = b?[key] {
                        if mine.持有 == old.持有 {
                            chosen.持有 = theirs.持有
                        } else if theirs.持有 == old.持有 {
                            chosen.持有 = mine.持有
                        }
                    } else if b == nil {
                        // 第一次同步：有记录的一边优先
                        chosen.持有 = chosen.持有 ?? mine.持有 ?? theirs.持有
                    } else {
                        // 基准里还没有这部作品，两边各自加入：有记录的一边优先
                        chosen.持有 = chosen.持有 ?? mine.持有 ?? theirs.持有
                    }
                }
                result.append(chosen)
            }
        }
        return result
    }

    @discardableResult
    private func 上传(_ body: Data, owner: String, 版本: String, 密钥ID keyID: String?) async throws -> Int {
        struct 响应: Decodable {
            let owner: String
            let versions: [云端备份版本]
        }
        let response = try await 发送(
            响应.self, 路径: "libraries/\(owner)", 方法: "PUT", 内容: body,
            内容类型: "application/octet-stream", 需要登录: true,
            断言密钥: await 设备验证.已登记密钥(),
            额外头: ["If-Match": 版本].merging(keyID.map { ["X-PaperVN-Library-Key": $0] } ?? [:]) { $1 }
        )
        云端资料库.removeAll { $0.owner == owner }
        云端资料库.insert(PaperVN.云端资料库(owner: response.owner, versions: response.versions), at: 0)
        return response.versions.last?.version ?? 0
    }

    func 下载(owner: String, 版本 version: Int) async throws -> 资料库快照 {
        var data = try await 原始请求(
            路径: "libraries/\(owner)/versions/\(version)", 方法: "GET", 需要登录: true,
            额外头: ["X-PaperVN-Accepts-Encrypted": "1"]
        )
        if 高级数据保护.是密文(data) {
            guard let accountID = 资料?.id, let key = 资料库密钥存储.读取(账户ID: accountID, 密钥ID: 高级数据保护.密钥ID(data)),
                  key.keyID == 高级数据保护.密钥ID(data) else { throw PaperAccount错误.需要恢复密钥 }
            data = try 高级数据保护.解密(data, 密钥: key, 账户ID: accountID, 所有者: owner)
        }
        guard let json = try? (data as NSData).decompressed(using: .zlib) as Data,
              let snapshot = try? 资料库快照.解码器().decode(资料库快照.self, from: json) else {
            throw PaperAccount错误.无效响应
        }
        return snapshot
    }

    // MARK: 更改历史

    private struct 历史月份信息: Decodable {
        let month: String
        let version: Int
        let encrypted: Bool
    }

    /// 更改历史与云端双向合并：先取回其他设备更新过的月份，再上传本机有新事件的月份。
    /// 只在资料库已经备份到云端之后进行（服务器只给备份过的资料库保存历史）。
    func 同步更改历史() async throws {
        await 本地资料库.shared.等待载入()
        guard isLoggedIn, let owner = 本地资料库.shared.所有者, 本地资料库.shared.可写入,
              owner.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil,
              云端资料库.contains(where: { $0.owner == owner }),
              let accountID = 资料?.id else { return }
        let history = 资料库更改历史.shared
        let libraryKey = try 当前资料库密钥()

        for _ in 0..<3 {
            struct 列表: Decodable { let months: [历史月份信息] }
            let remote = try await 发送(列表.self, 路径: "libraries/\(owner)/history", 方法: "GET", 需要登录: true).months
            guard 本地资料库.shared.所有者 == owner else { return }
            for item in remote where history.月份状态(item.month, owner: owner)?.version != item.version {
                guard let file = try await 下载更改历史(owner: owner, month: item.month, 账户ID: accountID) else { continue }
                history.合并云端(file, 版本: item.version, 密钥ID: item.encrypted ? libraryKey?.keyID : nil, owner: owner)
            }

            var conflict = false
            for month in history.待上传月份(owner: owner, 密钥ID: libraryKey?.keyID) {
                let file = history.读取(month: month, owner: owner)
                try 本地数据加密.检查可用()
                let json = try 资料库快照.编码器().encode(file)
                guard let compressed = try? (json as NSData).compressed(using: .zlib) as Data else { throw PaperAccount错误.无效响应 }
                let body = try await 加密上传内容(compressed, 密钥: libraryKey, 所有者: "\(owner)/history/\(month)")
                let version = history.月份状态(month, owner: owner)?.version
                struct 上传响应: Decodable { let version: Int }
                do {
                    let response = try await 发送(
                        上传响应.self, 路径: "libraries/\(owner)/history/\(month)", 方法: "PUT", 内容: body,
                        内容类型: "application/octet-stream", 需要登录: true,
                        断言密钥: await 设备验证.已登记密钥(),
                        额外头: ["If-Match": version.map(String.init) ?? "*"]
                            .merging(libraryKey.map { ["X-PaperVN-Library-Key": $0.keyID] } ?? [:]) { $1 }
                    )
                    history.标记已上传(month, 版本: response.version, 密钥ID: libraryKey?.keyID, 已上传事件: Set(file.events.map(\.id)), owner: owner)
                } catch let error as PaperAccount错误 where error.code == "version_conflict" {
                    // 其他设备刚上传了这个月：下一轮取回合并后再传
                    conflict = true
                }
            }
            if !conflict { return }
        }
    }

    /// 读取一个月的更改历史。是密文而此设备没有对应的密钥时返回 nil（不覆盖云端，等输入恢复密钥之后再合并）。
    private func 下载更改历史(owner: String, month: String, 账户ID accountID: String) async throws -> 资料库历史月份? {
        var data = try await 原始请求(路径: "libraries/\(owner)/history/\(month)", 方法: "GET", 需要登录: true)
        if 高级数据保护.是密文(data) {
            guard let key = 资料库密钥存储.读取(账户ID: accountID, 密钥ID: 高级数据保护.密钥ID(data)), key.keyID == 高级数据保护.密钥ID(data) else { return nil }
            data = try 高级数据保护.解密(data, 密钥: key, 账户ID: accountID, 所有者: "\(owner)/history/\(month)")
        }
        guard let json = try? (data as NSData).decompressed(using: .zlib) as Data,
              let file = try? 资料库快照.解码器().decode(资料库历史月份.self, from: json),
              file.month == month else { throw PaperAccount错误.无效响应 }
        return file
    }

    /// 第三方 App 传入的游玩路径和已授权的 App。
    func 读取游玩路径() async throws -> 游玩路径内容 {
        try await 发送(游玩路径内容.self, 路径: "play-history", 方法: "GET", 需要登录: true)
    }

    /// 在 PaperVN 中运行视觉小说的时间。服务器按作品和起止时间去重，重发不会重复。
    func 上传游玩路径(_ sessions: [(vn: String, startedAt: Date, endedAt: Date)]) async throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let body = try JSONSerialization.data(withJSONObject: [
            "sessions": sessions.map {
                ["vn": $0.vn, "startedAt": formatter.string(from: $0.startedAt), "endedAt": formatter.string(from: $0.endedAt)]
            },
        ])
        _ = try await 发送(空响应.self, 路径: "play-history", 方法: "POST", 内容: body, 需要登录: true)
    }

    /// PotatoVN 等只按天记录的来源：用这一来源的全部记录替换服务器上已有的。返回服务器是否有改动。
    func 替换按天游玩记录(来源 source: String, _ days: [(vn: String, date: String, seconds: Int)]) async throws -> Bool {
        struct 响应: Decodable { let changed: Bool }
        let body = try JSONSerialization.data(withJSONObject: [
            "source": source,
            "days": days.map { ["vn": $0.vn, "date": $0.date, "seconds": $0.seconds] as [String: Any] },
        ])
        return try await 发送(响应.self, 路径: "play-history/days", 方法: "PUT", 内容: body, 需要登录: true).changed
    }

    func 移除已授权App(_ id: String) async throws -> [已授权App] {
        struct 响应: Decodable { let apps: [已授权App] }
        return try await 发送(响应.self, 路径: "connected-apps/\(id)", 方法: "DELETE", 需要登录: true).apps
    }

    // MARK: 访问令牌

    /// 反馈、翻译和数据维护不登录也能用：已登录时返回令牌，未登录时返回 nil。
    func 可选访问令牌() async throws -> String? {
        isLoggedIn ? try await 访问令牌() : nil
    }

    /// 把这台设备关联到已登录的账户（解除限制的设置和设备上的内容）。
    func 关联设备() async {
        guard let id = 资料?.id, let token = try? await 访问令牌() else { return }
        await 敏感内容网页设置.关联Paper账户(accountID: id, token: token)
    }

    /// 其他服务（反馈、Today 推荐、翻译）使用的访问令牌，快过期时自动刷新。
    func 访问令牌() async throws -> String {
        if 登录已过期 { throw PaperAccount错误.登录已过期 }
        if 凭据待读取, let stored = try? 凭据存储.read() {
            凭据待读取 = false
            凭据 = stored
            if 资料 != stored.account { 资料 = stored.account }
        }
        if 凭据待保存, let 凭据 { 保存凭据(凭据) }
        guard var credentials = 凭据 else { throw 凭据待读取 ? PaperAccount错误.无效响应 : PaperAccount错误.未登录 }
        if credentials.accessTokenExpiresAt.timeIntervalSinceNow < 60 {
            credentials = try await 刷新()
        }
        return credentials.accessToken
    }

    private func 刷新() async throws -> PaperAccount凭据 {
        if let 刷新任务 { return try await 刷新任务.value }
        guard let refreshToken = 凭据?.refreshToken else { throw PaperAccount错误.未登录 }
        let task = Task { [weak self] () throws -> PaperAccount凭据 in
            guard let self else { throw PaperAccount错误.未登录 }
            let data = try JSONSerialization.data(withJSONObject: ["refreshToken": refreshToken])
            do {
                let response = try await self.发送(
                    令牌响应.self, 路径: "refresh", 方法: "POST", 内容: data,
                    断言密钥: await self.设备验证.已登记密钥()
                )
                let credentials = PaperAccount凭据(
                    accessToken: response.accessToken,
                    accessTokenExpiresAt: response.accessTokenExpiresAt,
                    refreshToken: response.refreshToken,
                    account: response.account
                )
                self.保存凭据(credentials)
                return credentials
            } catch let error as PaperAccount错误 where error.code == "account_not_found" {
                // 账户已经删除（例如在其他设备上注销）
                self.清除本机凭据()
                throw error
            } catch let error as PaperAccount错误 where error.code == "session_expired" || error.code?.hasPrefix("app_attest") == true {
                self.标记登录已过期()
                throw PaperAccount错误.登录已过期
            }
        }
        刷新任务 = task
        defer { 刷新任务 = nil }
        return try await task.value
    }

    private func 保存凭据(_ credentials: PaperAccount凭据) {
        do {
            try 凭据存储.save(credentials)
            凭据待保存 = false
        } catch {
            凭据待保存 = true
        }
        凭据 = credentials
        凭据待读取 = false
        if 资料?.id != credentials.account.id {
            高级数据保护设置 = UserDefaults.standard.data(forKey: Self.保护缓存键(credentials.account.id))
                .flatMap { try? JSONDecoder().decode(高级数据保护.云端设置.self, from: $0) }
            保护迁移状态 = nil
        }
        if 资料 != credentials.account { 资料 = credentials.account }
        if let data = try? JSONEncoder().encode(credentials.account) {
            UserDefaults.standard.set(data, forKey: PaperAccount配置.资料副本键)
        }
        if 登录已过期 {
            登录已过期 = false
            UserDefaults.standard.removeObject(forKey: PaperAccount配置.登录已过期键)
            备份错误 = nil
        }
    }

    // MARK: 设备验证

    private func 获取挑战() async throws -> String {
        struct 响应: Decodable { let challenge: String }
        return try await 发送(响应.self, 路径: "challenge", 方法: "POST").challenge
    }

    private func 登记设备(_ keyID: String, _ attestation: Data, _ challenge: String) async throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "keyID": keyID,
            "attestation": attestation.base64EncodedString(),
            "challenge": challenge,
        ])
        _ = try await 发送(空响应.self, 路径: "attestations", 方法: "POST", 内容: data)
    }

    /// 注销时重新验证用的挑战。
    func 新挑战() async throws -> String { try await 获取挑战() }

    // MARK: 请求

    private struct 空响应: Decodable {}

    private func 发送<T: Decodable>(
        _ type: T.Type,
        路径 path: String,
        方法 method: String,
        内容 body: Data? = nil,
        内容类型 contentType: String = "application/json",
        需要登录: Bool = false,
        断言密钥: String? = nil,
        额外头: [String: String] = [:]
    ) async throws -> T {
        let data = try await 原始请求(
            路径: path, 方法: method, 内容: body, 内容类型: contentType,
            需要登录: 需要登录, 断言密钥: 断言密钥, 额外头: 额外头
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: text))
        }
        if T.self == 空响应.self, let empty = 空响应() as? T { return empty }
        guard let value = try? decoder.decode(T.self, from: data) else { throw PaperAccount错误.无效响应 }
        return value
    }

    private func 原始请求(
        路径 path: String,
        方法 method: String,
        内容 body: Data? = nil,
        内容类型 contentType: String = "application/json",
        需要登录: Bool = false,
        断言密钥: String? = nil,
        额外头: [String: String] = [:]
    ) async throws -> Data {
        let accountID = 资料?.id
        let 可重试 = 资料库同步请求.同步中 && (method == "GET" || method == "PUT")
        return try await 资料库同步请求.重试(允许: 可重试) {
            if 可重试, self.资料?.id != accountID { throw CancellationError() }
            return try await self.执行原始请求(
                路径: path, 方法: method, 内容: body, 内容类型: contentType,
                需要登录: 需要登录, 断言密钥: 断言密钥, 额外头: 额外头
            )
        }
    }

    private func 执行原始请求(
        路径 path: String,
        方法 method: String,
        内容 body: Data? = nil,
        内容类型 contentType: String = "application/json",
        需要登录: Bool = false,
        断言密钥: String? = nil,
        额外头: [String: String] = [:],
        已重试: Bool = false
    ) async throws -> Data {
        let url = PaperAccount配置.地址.appending(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        for (key, value) in 额外头 { request.setValue(value, forHTTPHeaderField: key) }
        if 需要登录 {
            request.setValue("Bearer \(try await 访问令牌())", forHTTPHeaderField: "Authorization")
        }
        if let keyID = 断言密钥,
           let assertion = await 设备验证.断言(密钥: keyID, 方法: method, 路径: url.path(), 内容: body ?? Data()) {
            request.setValue(keyID, forHTTPHeaderField: "X-PaperVN-Key-ID")
            request.setValue(assertion.断言, forHTTPHeaderField: "X-PaperVN-Assertion")
            request.setValue(assertion.时间, forHTTPHeaderField: "X-PaperVN-Timestamp")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PaperAccount错误.无效响应 }
        if (200..<300).contains(http.statusCode) { return data }
        if 资料库同步请求.同步中, [408, 504].contains(http.statusCode) { throw URLError(.timedOut) }
        let error = (try? JSONDecoder().decode(错误响应.self, from: data))
            .map { PaperAccount错误.服务(code: $0.error.code, message: $0.error.message) } ?? .无效响应
        // 访问令牌刚好过期：刷新后重试一次
        if 需要登录, !已重试, http.statusCode == 401, ["account_token_expired", "account_token_invalid"].contains(error.code) {
            _ = try await 刷新()
            return try await 执行原始请求(
                路径: path, 方法: method, 内容: body, 内容类型: contentType,
                需要登录: true, 断言密钥: 断言密钥, 额外头: 额外头, 已重试: true
            )
        }
        if http.statusCode == 401, error.code == "account_not_found" { 清除本机凭据() }
        // 设备密钥失效（例如恢复了其他设备的备份）：废弃后不带设备验证重试一次
        if !已重试, 断言密钥 != nil, path != "refresh", path != "sign-in", error.code?.hasPrefix("app_attest") == true {
            await 设备验证.废弃()
            return try await 执行原始请求(
                路径: path, 方法: method, 内容: body, 内容类型: contentType,
                需要登录: 需要登录, 断言密钥: nil, 额外头: 额外头, 已重试: true
            )
        }
        throw error
    }
}

/// App Attest：证明请求来自 App Store 上正版的 PaperVN，阻止脚本批量注册与刷接口。
/// 不支持的设备（例如模拟器）照常登录，只是服务器对这类请求的限制更严格。
actor PaperAccount设备验证 {
    private let 密钥键 = "paperAccountAppAttestKeyID"
    private let 已登记键 = "paperAccountAppAttestRegistered"

    /// 已经在服务器上登记过的密钥；没有时返回 nil。
    func 已登记密钥() -> String? {
        guard UserDefaults.standard.bool(forKey: 已登记键) else { return nil }
        return UserDefaults.standard.string(forKey: 密钥键)
    }

    /// 返回已登记的密钥；还没有时生成并登记。不支持或失败时返回 nil。
    func 可用密钥(
        获取挑战: @Sendable () async throws -> String,
        登记: @Sendable (String, Data, String) async throws -> Void
    ) async -> String? {
        if let key = 已登记密钥() { return key }
        let service = DCAppAttestService.shared
        guard service.isSupported else { return nil }
        do {
            let keyID = try await service.generateKey()
            let challenge = try await 获取挑战()
            let attestation = try await service.attestKey(keyID, clientDataHash: Data(SHA256.hash(data: Data(challenge.utf8))))
            try await 登记(keyID, attestation, challenge)
            UserDefaults.standard.set(keyID, forKey: 密钥键)
            UserDefaults.standard.set(true, forKey: 已登记键)
            return keyID
        } catch {
            return nil
        }
    }

    func 废弃() {
        UserDefaults.standard.removeObject(forKey: 密钥键)
        UserDefaults.standard.removeObject(forKey: 已登记键)
    }

    /// 对请求生成断言。覆盖的内容与服务器的 `assertionClientData` 一致：方法、路径、时间与请求体的 SHA256。
    func 断言(密钥 keyID: String, 方法 method: String, 路径 path: String, 内容 body: Data) async -> (断言: String, 时间: String)? {
        let timestamp = String(Int(Date.now.timeIntervalSince1970 * 1000))
        let bodyHash = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let clientData = Data("\(method)\n\(path)\n\(timestamp)\n\(bodyHash)".utf8)
        guard let assertion = try? await DCAppAttestService.shared.generateAssertion(
            keyID, clientDataHash: Data(SHA256.hash(data: clientData))
        ) else { return nil }
        return (assertion.base64EncodedString(), timestamp)
    }
}

/// 上一次与 Paper Account 同步时云端的版本与内容，作为下一次三方合并的基准。
nonisolated struct PaperAccount资料库同步状态: Codable {
    var 版本: Int?
    var 条目: [本地资料库条目] = []
    /// 当时云端的最近更改，三方合并最近更改用。
    var 更改ID: [UUID]?
    /// 当时云端版本用的高级数据保护密钥，普通版本为 nil。
    var 密钥ID: String?

    static func 文件地址(_ owner: String) -> URL {
        let safeOwner = owner.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? owner
        return URL.applicationSupportDirectory
            .appending(path: "Paper Account同步", directoryHint: .isDirectory)
            .appending(path: "\(safeOwner).json")
    }

    static func 读取(_ owner: String) -> Self? {
        try? 本地数据加密.读取(Self.self, 从: 文件地址(owner), 解码器: 资料库快照.解码器())
    }

    func 保存(_ owner: String) {
        let url = Self.文件地址(owner)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? 资料库快照.编码器().encode(self) else { return }
        try? 本地数据加密.写入(data, 到: url)
    }
}
