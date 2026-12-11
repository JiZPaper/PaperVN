import AuthenticationServices
import SwiftUI
import Combine
import Foundation
import Security
#if canImport(UIKit)
import UIKit
#endif

/// VNDB Token保存在App自己的钥匙串组中。
struct VNDBCredentialStore {
    private static let store = 钥匙串原始存储(service: "com.jizpaper.PaperVN", account: "vndbToken")

    func readToken() throws -> String? {
        do {
            guard let data = try Self.store.readData(),
                  let token = String(data: data, encoding: .utf8),
                  !token.isEmpty else { return nil }
            return token
        } catch let 平台账户错误.keychain(status) {
            throw KeychainError(status: status)
        }
    }

    func saveToken(_ token: String) throws {
        do {
            try Self.store.saveData(Data(token.utf8))
        } catch let 平台账户错误.keychain(status) {
            throw KeychainError(status: status)
        }
    }

    func deleteToken() {
        Self.store.delete()
    }

    private struct KeychainError: Error {
        let status: OSStatus
    }
}

struct VNDB账户 {
    let userID: String
    let username: String
    let 已登录: Bool

    var 用户ID: String { userID }
    var 用户名: String { username }
}

@MainActor
class 用户登录: ObservableObject {
    @Published private(set) var token: String = ""
    @Published var isLoggedIn = false
    @Published private(set) var isRestoringSession = true
    @Published var username: String = ""
    @Published var userID: String = ""
    @Published var errorMessage: String?

    /// 可以使用资料库：登录了VNDB，或者因为登录了 Paper Account、其他平台而有本地资料库。
    /// 没登录VNDB时，视觉小说的读写改用本地资料库（见 VNDB服务 的资料库方法）。
    var 可使用资料库: Bool {
        (isLoggedIn && !token.isEmpty && !userID.isEmpty) || 本地资料库.shared.所有者 != nil
    }

    private let baseURL = "https://api.vndb.org/kana"
    private let credentialStore = VNDBCredentialStore()
    private var authenticationGeneration = 0
    private var credentialStoreUnavailable = false

    private enum AuthInfoRequestError: Error, Equatable {
        case unauthorized
        case invalidResponse
        case unexpectedStatus(Int)
    }

    init(previewing: Bool = false) {
        let isRunningForPreviews = ProcessInfo.processInfo.environment[
            "XCODE_RUNNING_FOR_PREVIEWS"
        ] == "1"

        if (previewing || isRunningForPreviews) && 开发环境配置.启用开发环境自动登录 {
            if let devToken = 开发环境配置.预设Token {
                self.token = devToken
                self.username = UserDefaults.standard.string(forKey: "vndbUsername") ?? ""
                self.userID = UserDefaults.standard.string(forKey: "vndbUserID") ?? ""
                self.isLoggedIn = !self.userID.isEmpty
                self.isRestoringSession = false

                if self.userID.isEmpty {
                    Task { @MainActor in
                        await self.fetchUserInfo(using: devToken, shouldPersist: true, generation: 0)
                    }
                }
            } else {
                isRestoringSession = false
            }
            return
        }

        guard !previewing && !isRunningForPreviews else {
            isRestoringSession = false
            return
        }

        username = UserDefaults.standard.string(
            forKey: "vndbUsername"
        ) ?? ""
        userID = UserDefaults.standard.string(
            forKey: "vndbUserID"
        ) ?? ""

        do {
            try migrateLegacyToken()
            token = try credentialStore.readToken() ?? ""

            if token.isEmpty,
               开发环境配置.启用开发环境自动登录,
               let devToken = 开发环境配置.预设Token {
                token = devToken
                try credentialStore.saveToken(devToken)
            }

            敏感内容网页设置.移除旧版本地解锁()
            if !token.isEmpty {
                try credentialStore.saveToken(token)
            }
            checkLoginStatus()
        } catch {
            credentialStoreUnavailable = true
            isLoggedIn = !userID.isEmpty
            isRestoringSession = false
            errorMessage = userID.isEmpty
                ? nil
                : String(localized: "暂时无法读取登录凭据，请稍后再试。")
        }
    }

    func checkLoginStatus() {
        authenticationGeneration += 1
        guard !token.isEmpty else {
            if credentialStoreUnavailable {
                isLoggedIn = !userID.isEmpty
                isRestoringSession = false
                return
            }
            clearUserMetadata()
            isLoggedIn = false
            isRestoringSession = false
            return
        }

        isRestoringSession = true
        isLoggedIn = !userID.isEmpty
        let savedToken = token
        let generation = authenticationGeneration
        Task { await fetchUserInfo(using: savedToken, shouldPersist: false, generation: generation) }
    }

    func login(with newToken: String) async {
        authenticationGeneration += 1
        credentialStoreUnavailable = false
        let generation = authenticationGeneration
        let candidate = newToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else {
            clearSession()
            errorMessage = String(localized: "请粘贴Token。")
            return
        }
        await fetchUserInfo(using: candidate, shouldPersist: true, generation: generation)
    }

    func logout() {
        authenticationGeneration += 1
        credentialStoreUnavailable = false
        clearSession()
        errorMessage = nil
    }

    private func migrateLegacyToken() throws {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "vndbToken") != nil else { return }

        if try credentialStore.readToken() != nil {
            defaults.removeObject(forKey: "vndbToken")
            return
        }

        guard let legacyToken = defaults.string(forKey: "vndbToken")?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !legacyToken.isEmpty else {
            defaults.removeObject(forKey: "vndbToken")
            return
        }
        try credentialStore.saveToken(legacyToken)
        defaults.removeObject(forKey: "vndbToken")
    }

    private func clearSession() {
        credentialStore.deleteToken()
        token = ""
        isLoggedIn = false
        clearUserMetadata()
        isRestoringSession = false
    }

    private func clearUserMetadata() {
        username = ""
        userID = ""
        UserDefaults.standard.removeObject(forKey: "vndbUsername")
        UserDefaults.standard.removeObject(forKey: "vndbUserID")
    }

    private func fetchUserInfo(
        using candidate: String,
        shouldPersist: Bool,
        generation: Int
    ) async {
        let authURL = URL(string: "\(baseURL)/authinfo")!
        var request = URLRequest(url: authURL)
        request.setValue("Token \(candidate)", forHTTPHeaderField: "Authorization")

        do {
            let (data, http) = try await PaperVNConnect网络设置.发送请求(
                request,
                session: .shared
            )
            if http.statusCode == 401 {
                throw AuthInfoRequestError.unauthorized
            }
            guard http.statusCode == 200 else {
                throw AuthInfoRequestError.unexpectedStatus(http.statusCode)
            }

            let authInfo = try JSONDecoder().decode(AuthInfo.self, from: data)
            guard generation == authenticationGeneration else { return }
            if shouldPersist {
                try credentialStore.saveToken(candidate)
            }
            self.token = candidate
            self.username = authInfo.username
            self.userID = authInfo.id
            self.isLoggedIn = true
            self.isRestoringSession = false
            self.errorMessage = nil
            UserDefaults.standard.set(
                authInfo.username,
                forKey: "vndbUsername"
            )
            UserDefaults.standard.set(
                authInfo.id,
                forKey: "vndbUserID"
            )
        } catch {
            guard generation == authenticationGeneration else { return }
            if (error as? AuthInfoRequestError) == .unauthorized {
                clearSession()
                self.errorMessage = shouldPersist
                    ? String(localized: "Token无效。")
                    : nil
            } else if shouldPersist {
                isRestoringSession = false
                self.errorMessage = String(
                    localized: "无法验证Token，请检查网络连接后再试。"
                )
            } else {
                isLoggedIn = !token.isEmpty && !userID.isEmpty
                isRestoringSession = false
                self.errorMessage = nil
            }
        }
    }
}

struct AuthInfo: Codable {
    let id: String
    let username: String
}

enum 开发环境配置 {
    static let 预设Token: String? = {
        #if DEBUG
        // 在Scheme的环境变量中设置，不要写进源码。
        let token = ProcessInfo.processInfo.environment["PAPERVN_DEV_VNDB_TOKEN"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return token?.isEmpty == false ? token : nil
        #else
        return nil
        #endif
    }()

    static let 启用开发环境自动登录: Bool = {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }()
}
