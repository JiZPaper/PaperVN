import AVKit
import Combine
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import Observation
import SwiftUI


enum Today推荐状态: String, Codable, Sendable {
    case pending = "pending"
    case approved = "approved"
    case rejected = "rejected"
    case canceled = "canceled"

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        // 早期服务端用过英式拼法，读取旧投稿时与现行状态合并。
        if value == "cancelled" {
            self = .canceled
        } else if let status = Self(rawValue: value) {
            self = status
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "未知的Today推荐状态：\(value)"
            )
        }
    }
}

struct Today推荐项目: Decodable, Identifiable, Sendable {
    let submissionNumber: Int
    /// Paper账户提交的记录不再保存VNDB用户ID，服务端因此会返回null。
    let vndbID: String?
    let vndbUsername: String?
    let nickname: String?
    let vnID: String
    let vnTitle: String
    let description: String
    let title: String?
    let defaultLanguage: String?
    let submissionTranslations: Today推荐多语言内容?
    let visualNovelImage: String?
    let submittedAt: String
    let status: Today推荐状态
    let displayDate: String?
    let reviewNote: String?

    var id: Int { submissionNumber }

    var displayID: String { "T\(submissionNumber)" }

    /// 与服务端一致：已通过的推荐不能再编辑。
    var 可编辑: Bool {
        switch status {
        case .approved: return false
        case .pending: return displayDate?.isEmpty ?? true
        case .rejected, .canceled: return true
        }
    }

    var displayName: String {
        vndbUsername ?? "匿名"
    }

    func localizedTitle(locale: Locale) -> String {
        submissionTranslations?.标题(locale: locale, fallback: title ?? vnTitle) ?? title ?? vnTitle
    }

    func localizedDescription(locale: Locale) -> String {
        submissionTranslations?.正文(locale: locale, fallback: description) ?? description
    }

    var statusText: String {
        switch status {
        case .pending: return "已提交"
        case .approved:
            guard let displayDate,
                  !displayDate.isEmpty,
                  displayDate <= Today日期工具.string(from: Date()) else {
                return "已通过"
            }
            return "已展示"
        case .rejected: return "已拒绝"
        case .canceled: return "已取消"
        }
    }

}

struct Today公开推荐内容: Decodable, Sendable {
    let vnID: String
    let vnTitle: String
    let nickname: String?
    let description: String
    let title: String?
    let translations: Today推荐多语言内容?
    let displayDate: String?

    func localizedDescription(locale: Locale) -> String {
        translations?.正文(locale: locale, fallback: description) ?? description
    }
}

/// 视觉小说补上“v”；动画、漫画与轻小说的编号（“a5114”）保持不变。
func 标准化视觉小说ID(_ value: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return trimmed }
    if 作品搜索结果.解析(trimmed) != nil { return trimmed }

    let suffix = trimmed.drop { character in
        character == "v" || character == "V"
    }
    return "v\(suffix)"
}

struct Today提交资格: Decodable, Sendable {
    let available: Bool
    let canSubmit: Bool
    let dailyCount: Int?
    let dailyLimit: Int
    let error: Today提交资格错误?
    let warning: Today提交资格错误?

    var isAllowed: Bool {
        available && canSubmit
    }
}

struct Today提交资格错误: Decodable, Sendable {
    let type: String
    let message: String
}

struct PaperVNToday推荐服务 {
    private let baseURL = URL(string: "https://papervn.jizpaper.com/")!

    enum ServiceError: LocalizedError {
        case rateLimitExceeded
        case duplicateOwn
        case duplicatePending(message: String)
        case duplicateRejected(message: String)
        case duplicateByOthers(message: String)
        case unauthorized
        case invalidData
        case unavailable
        case server(code: String, message: String)

        var errorDescription: String? {
            switch self {
            case .rateLimitExceeded: return "每个VNDB ID每日最多提交5个推荐。"
            case .duplicateOwn: return "7天内不可重复推荐相同作品。"
            case .duplicatePending(let message): return message
            case .duplicateRejected(let message): return message
            case .duplicateByOthers(let message): return message
            case .unauthorized: return "需要登录Paper账户才能提交推荐。"
            case .invalidData: return "提交的数据格式不正确。"
            case .unavailable: return "服务器当前不可用，请稍后再试。"
            case .server(_, let message): return message
            }
        }

        var alertTitle: String {
            switch self {
            case .rateLimitExceeded: return "已达到每日提交限额"
            case .duplicateOwn: return "无法重复推荐"
            case .duplicatePending: return "合并重复推荐"
            case .duplicateRejected: return "被拒绝的重复推荐"
            case .duplicateByOthers: return "无法重复推荐"
            case .unauthorized: return "需要登录"
            case .invalidData: return "数据错误"
            case .unavailable: return "无法加载"
            case .server: return "服务器错误"
            }
        }

        var alertMessage: String {
            errorDescription ?? ""
        }
    }

    func 获取我的推荐(vndbID: String) async throws -> [Today推荐项目] {
        struct RecommendationsResponse: Decodable {
            let recommendations: [Today推荐项目]
        }

        let response: RecommendationsResponse = try await request(
            path: "/today/recommendations?vndbID=\(vndbID)",
            method: "GET",
            body: Optional<EmptyRequest>.none
        )
        return response.recommendations
    }

    func 获取公开推荐(vnID: String, displayDate: String? = nil) async throws -> Today公开推荐内容? {
        struct PublicRecommendationResponse: Decodable {
            let recommendation: Today公开推荐内容?
        }

        var path = "/today/public-recommendation?vnID=\(标准化视觉小说ID(vnID))"
        if let displayDate { path += "&displayDate=\(displayDate)" }
        let response: PublicRecommendationResponse = try await request(
            path: path,
            method: "GET",
            body: Optional<EmptyRequest>.none
        )
        return response.recommendation
    }

    func 检查提交资格(vndbID: String, vnID: String? = nil) async throws -> Today提交资格 {
        var path = "/today/submission-status?vndbID=\(vndbID)"
        if let vnID {
            path += "&vnID=\(标准化视觉小说ID(vnID))"
        }

        let eligibility: Today提交资格 = try await request(
            path: path,
            method: "GET",
            body: Optional<EmptyRequest>.none
        )

        guard eligibility.available else {
            throw ServiceError.unavailable
        }
        guard eligibility.canSubmit else {
            throw Self.serviceError(for: eligibility.error)
        }
        return eligibility
    }

    func 检查是否需要同意隐私政策(vndbID: String) async throws -> Bool {
        struct ConsentResponse: Decodable {
            let needsConsent: Bool
        }

        let response: ConsentResponse = try await request(
            path: "/today/needs-privacy-consent?vndbID=\(vndbID)",
            method: "GET",
            body: Optional<EmptyRequest>.none
        )
        return response.needsConsent
    }

    func 记录隐私政策同意(vndbID: String) async throws {
        struct ConsentRequest: Encodable {
            let vndbID: String
        }

        struct ConsentResponse: Decodable {
            let consented: Bool
        }

        let _: ConsentResponse = try await request(
            path: "/today/privacy-consent",
            method: "POST",
            body: ConsentRequest(vndbID: vndbID)
        )
    }

    func 提交推荐(
        vndbID: String,
        vndbUsername: String?,
        vnID: String,
        vnTitle: String,
        imageURL: String? = nil,
        description: String,
        title: String,
        defaultLanguage: String,
        translations: Today推荐多语言内容
    ) async throws -> Today提交资格错误? {
        /// 动画、漫画与轻小说也用 vnID 字段，值是作品编号（例如“a5114”）；服务器查不到它们的封面，由 App 一起提交。
        struct SubmissionRequest: Encodable {
            let vndbID: String
            let vndbUsername: String?
            let vnID: String
            let vnTitle: String
            let visualNovelImage: String?
            let description: String
            let title: String
            let defaultLanguage: String
            let translations: Today推荐多语言内容
        }

        struct SubmissionResponse: Decodable {
            let warning: Today提交资格错误?
        }

        let submission = SubmissionRequest(
            vndbID: vndbID,
            vndbUsername: vndbUsername,
            vnID: vnID,
            vnTitle: vnTitle,
            visualNovelImage: imageURL,
            description: description,
            title: title,
            defaultLanguage: defaultLanguage,
            translations: translations
        )

        let response: SubmissionResponse = try await request(
            path: "/today/submit",
            method: "POST",
            body: submission
        )
        return response.warning
    }

    func 编辑推荐(
        vndbID: String,
        submissionNumber: Int,
        defaultLanguage: String,
        translations: Today推荐多语言内容
    ) async throws {
        struct EditRequest: Encodable {
            let vndbID: String
            let defaultLanguage: String
            let translations: Today推荐多语言内容
        }
        let _: Today推荐项目 = try await request(
            path: "/today/recommendations/SUB\(submissionNumber)",
            method: "PUT",
            body: EditRequest(vndbID: vndbID, defaultLanguage: defaultLanguage, translations: translations)
        )
    }

    func 取消推荐(
        vndbID: String,
        submissionNumber: Int,
        从服务器删除: Bool
    ) async throws {
        struct MutationRequest: Encodable {
            let vndbID: String
        }

        struct 删除响应: Decodable {
            let deleted: Bool
        }

        let id = "SUB\(submissionNumber)"
        let path = 从服务器删除
            ? "/today/recommendations/\(id)"
            : "/today/recommendations/\(id)/cancel"
        let body = MutationRequest(vndbID: vndbID)

        if 从服务器删除 {
            let _: 删除响应 = try await request(
                path: path,
                method: "DELETE",
                body: body
            )
        } else {
            let _: Today推荐项目 = try await request(
                path: path,
                method: "POST",
                body: body
            )
        }
    }

    private func request<Response: Decodable, Body: Encodable>(
        path: String,
        method: String,
        body: Body?
    ) async throws -> Response {
        guard let url = endpointURL(path: path) else {
            throw ServiceError.invalidData
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // 推荐以 Paper Account 识别提交者；服务器看到令牌后忽略请求里的 vndbID
        if PaperAccount账户.shared.isLoggedIn,
           let token = try? await PaperAccount账户.shared.访问令牌() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw ServiceError.unavailable
        }
        guard let response = response as? HTTPURLResponse else {
            throw ServiceError.unavailable
        }
        guard (200...299).contains(response.statusCode) else {
            if let error = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                if let type = error.type {
                    switch type.uppercased() {
                    case "RATE_LIMIT_EXCEEDED", "RATE_LIMIT":
                        throw ServiceError.rateLimitExceeded
                    case "DUPLICATE_OWN":
                        throw ServiceError.duplicateOwn
                    case "DUPLICATE_PENDING":
                        throw ServiceError.duplicatePending(message: error.error)
                    case "DUPLICATE_REJECTED":
                        throw ServiceError.duplicateRejected(message: error.error)
                    case "DUPLICATE_BY_OTHERS":
                        throw ServiceError.duplicateByOthers(message: error.error)
                    default:
                        throw ServiceError.server(code: type, message: error.error)
                    }
                }
                throw ServiceError.server(code: "UNKNOWN", message: error.error)
            }
            if response.statusCode == 401 {
                throw ServiceError.unauthorized
            }
            throw ServiceError.unavailable
        }
        do {
            return try Self.decoder.decode(Response.self, from: data)
        } catch {
            throw ServiceError.invalidData
        }
    }

    private func endpointURL(path: String) -> URL? {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent(path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? ""),
            resolvingAgainstBaseURL: false
        ) else {
            return nil
        }

        let parts = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2 {
            components.queryItems = URLComponents(string: "?\(parts[1])")?.queryItems
        }
        return components.url
    }

    private static func serviceError(for error: Today提交资格错误?) -> ServiceError {
        guard let error else { return .unavailable }
        switch error.type.uppercased() {
        case "RATE_LIMIT_EXCEEDED", "RATE_LIMIT":
            return .rateLimitExceeded
        case "DUPLICATE_OWN":
            return .duplicateOwn
        case "DUPLICATE_PENDING":
            return .duplicatePending(message: error.message)
        case "DUPLICATE_REJECTED":
            return .duplicateRejected(message: error.message)
        case "DUPLICATE_BY_OTHERS", "DUPLICATE":
            return .duplicateByOthers(message: error.message)
        default:
            return .server(code: error.type, message: error.message)
        }
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private struct EmptyRequest: Encodable {}

    private struct ErrorResponse: Decodable {
        let error: String
        let type: String?

        private struct NestedError: Decodable {
            let code: String?
            let message: String?
        }

        private enum CodingKeys: String, CodingKey {
            case error
            case type
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let responseType = try container.decodeIfPresent(String.self, forKey: .type)

            if let message = try? container.decode(String.self, forKey: .error) {
                type = responseType
                error = message
                return
            }

            let nested = try container.decode(NestedError.self, forKey: .error)
            type = responseType ?? nested.code
            error = nested.message ?? "服务器返回了错误。"
        }
    }
}

@MainActor
@Observable
final class PaperVNToday推荐状态 {
    var 推荐列表: [Today推荐项目] = []
    var 正在加载 = false
    var 错误信息: String?
    private var 推荐列表加载成功 = false
    var 提交资格: Today提交资格?
    var 提交资格错误: String?
    var 正在检查提交资格 = false

    var 可以新建推荐: Bool {
        !正在加载
            && !正在检查提交资格
            && 错误信息 == nil
            && (提交资格?.isAllowed == true)
    }

    func 加载推荐列表(vndbID: String) async {
        正在加载 = true
        错误信息 = nil
        提交资格 = nil
        提交资格错误 = nil

        do {
            let service = PaperVNToday推荐服务()
            推荐列表 = try await service.获取我的推荐(vndbID: vndbID)
            推荐列表加载成功 = true
        } catch {
            推荐列表加载成功 = false
            错误信息 = error.localizedDescription
            推荐列表 = []
        }

        正在加载 = false
        await 刷新提交资格(vndbID: vndbID)
    }

    func 刷新提交资格(vndbID: String) async {
        正在检查提交资格 = true
        defer { 正在检查提交资格 = false }

        do {
            let service = PaperVNToday推荐服务()
            提交资格 = try await service.检查提交资格(vndbID: vndbID)
            提交资格错误 = nil
            if 推荐列表加载成功 {
                错误信息 = nil
            }
        } catch {
            提交资格 = nil
            提交资格错误 = error.localizedDescription
        }
    }
}

struct Today推荐页面: View {
    private static let 新建推荐转场ID = "today.recommendation.new"

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Namespace private var transitionNamespace
    @State private var state = PaperVNToday推荐状态()
    @State private var 显示新建页面 = false
    @State private var 待编辑推荐: Today推荐项目?
    @State private var 待取消推荐: Today推荐项目?
    @State private var 显示取消推荐提示 = false
    @State private var 显示取消错误 = false
    @State private var 取消错误信息: String?
    let vndbAccount: VNDB账户?

    var body: some View {
        NavigationStack {
            Group {
                if let account = vndbAccount {
                    推荐列表视图(vndbAccount: account)
                } else {
                    未登录视图()
                }
            }
            .navigationTitle("推荐作品")
            .平台柔和滚动边缘(for: .top)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("关闭", systemImage: "xmark")
                    }
                }

                if vndbAccount != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task {
                                guard let account = vndbAccount else { return }
                                await state.刷新提交资格(vndbID: account.用户ID)
                                if state.可以新建推荐 {
                                    显示新建页面 = true
                                }
                            }
                        } label: {
                            if state.正在检查提交资格 {
                                ProgressView()
                            } else {
                                工具栏圆形图标标签("新建推荐", systemImage: "square.and.pencil")
                            }
                        }
                        .disabled(!state.可以新建推荐)
                        .accessibilityLabel("新建推荐")
                        .matchedTransitionSource(
                            id: Self.新建推荐转场ID,
                            in: transitionNamespace
                        )
                    }
                    .平台可见优先级(.高)
                    .平台优先纵向栏()
                }
            }
        }
        .sheet(isPresented: $显示新建页面) {
            if let account = vndbAccount {
                Today推荐编辑页面(vndbAccount: account, state: state)
                    .presentationDetents([.fraction(0.98)])
                    .弹窗缩放转场(
                        sourceID: Self.新建推荐转场ID,
                        in: transitionNamespace
                    )
            }
        }
        .sheet(item: $待编辑推荐) { 推荐 in
            if let account = vndbAccount {
                Today推荐编辑页面(vndbAccount: account, state: state, 推荐: 推荐)
                    .presentationDetents([.fraction(0.98)])
            }
        }
        .alert("要取消推荐吗？", isPresented: $显示取消推荐提示) {
            Button("保持", role: .cancel) {
                待取消推荐 = nil
            }
            Button("取消推荐", role: .destructive) {
                执行取消推荐(从服务器删除: false)
            }
            Button("取消推荐并从服务器中删除", role: .destructive) {
                执行取消推荐(从服务器删除: true)
            }
        } message: {
            Text("取消推荐将返还今日推荐次数。如果你遇到了情有可原的情况，请使用“取消推荐并从服务器中删除”。")
        }
        .alert("无法取消推荐", isPresented: $显示取消错误) {
            Button("好") {
                显示取消错误 = false
                取消错误信息 = nil
            }
        } message: {
            Text(取消错误信息 ?? "服务器当前不可用，请稍后再试。")
        }
    }

    private func 请求取消推荐(_ 推荐: Today推荐项目) {
        guard 推荐.status == .pending else { return }
        待取消推荐 = 推荐
        显示取消推荐提示 = true
    }

    private func 执行取消推荐(从服务器删除: Bool) {
        guard let 推荐 = 待取消推荐,
              let account = vndbAccount else {
            return
        }
        待取消推荐 = nil

        Task {
            do {
                try await PaperVNToday推荐服务().取消推荐(
                    vndbID: account.用户ID,
                    submissionNumber: 推荐.submissionNumber,
                    从服务器删除: 从服务器删除
                )
                await state.加载推荐列表(vndbID: account.用户ID)
            } catch {
                取消错误信息 = error.localizedDescription
                显示取消错误 = true
            }
        }
    }

    @ViewBuilder
    private func 推荐列表视图(vndbAccount: VNDB账户) -> some View {
        List {
            if state.正在加载 {
                Section {
                    ForEach(0..<3, id: \.self) { _ in
                        Today推荐列表加载占位行()
                    }
                    .accessibilityHidden(true)
                } header: {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在加载…")
                    }
                    .textCase(nil)
                    .accessibilityElement(children: .combine)
                }
            } else if let 错误 = state.错误信息 {
                Section {
                    平台内容不可用视图(
                        "无法加载",
                        systemImage: "exclamationmark.triangle",
                        description: Text(错误)
                    )
                }
            } else if state.推荐列表.isEmpty {
                Section {
                    平台内容不可用视图(
                        "无已提交推荐",
                        systemImage: "square.and.pencil"
                    )
                }
            } else {
                Section {
                    ForEach(state.推荐列表) { 推荐 in
                        Button {
                            guard 推荐.可编辑 else { return }
                            待编辑推荐 = 推荐
                        } label: {
                            推荐行视图(推荐: 推荐)
                        }
                            .buttonStyle(.plain)
                            .accessibilityHint(推荐.可编辑 ? "轻点编辑推荐" : "已通过的推荐无法编辑")
                            .contextMenu {
                                if 推荐.status == .pending {
                                    Button(role: .destructive) {
                                        请求取消推荐(推荐)
                                    } label: {
                                        Label("取消推荐", systemImage: "pencil.slash")
                                    }
                                }
                            }
                            .swipeActions(
                                edge: .trailing,
                                allowsFullSwipe: true
                            ) {
                                if 推荐.status == .pending {
                                    Button {
                                        请求取消推荐(推荐)
                                    } label: {
                                        Label("取消推荐", systemImage: "pencil.slash")
                                    }
                                    .tint(.red)
                                }
                            }
                    }
                }
            }
        }
        .平台分组列表样式()
        .task {
            await state.加载推荐列表(vndbID: vndbAccount.用户ID)
        }
    }

    private func 推荐行视图(推荐: Today推荐项目) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: 推荐.localizedTitle(locale: locale))
                    .font(.body.weight(.semibold))
                    .lineLimit(2)

                Spacer(minLength: 0)

                Text(verbatim: formatDate(推荐.submittedAt))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }

            Text(verbatim: 推荐.localizedDescription(locale: locale))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(3)

            HStack {
                HStack(spacing: 6) {
                    Text(verbatim: 推荐.displayID)

                    if let nickname = 推荐.nickname?.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ), !nickname.isEmpty {
                        Text(verbatim: "·")
                        Text(verbatim: nickname)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)

                Text(verbatim: 推荐.statusText)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func 未登录视图() -> some View {
        ContentUnavailableView {
            Label("需要登录", systemImage: "person.crop.circle.badge.exclamationmark")
        } description: {
            Text("在“账户”中登录Paper账户后即可推荐作品")
        }
    }

    private func formatDate(_ dateString: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: dateString) ?? {
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: dateString)
        }()

        guard let date else {
            return dateString
        }

        return date.formatted(
            .dateTime
                .year()
                .month()
                .day()
                .locale(locale)
        )
    }
}

struct Today推荐列表加载占位行: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(
                cornerRadius: 列表封面布局.圆角(
                    horizontalSizeClass: horizontalSizeClass
                ),
                style: .continuous
            )
            .fill(Color.secondary.opacity(0.14))
            .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)

            VStack(alignment: .leading, spacing: 4) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.secondary.opacity(0.14))
                    .frame(width: 184, height: 16)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.secondary.opacity(0.10))
                    .frame(width: 132, height: 12)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.secondary.opacity(0.08))
                    .frame(width: 156, height: 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .allowsHitTesting(false)
    }
}

/// 推荐页面里选中的作品。视觉小说的编号是 VNDB ID，动画、漫画与轻小说是作品编号（例如“a5114”）。
struct Today视觉小说搜索结果: Identifiable, Sendable {
    let id: String
    let title: String
    let displayTitle: String
    var displayIsJapanese = false
    var displayLanguageCode: String? = nil
    let imageURL: String?
    var 类型: 作品类型 = .visualNovel

    /// 视觉小说显示 VNDB ID，其他作品显示类型。
    var 说明: String {
        类型 == .visualNovel ? id : 类型.localizedTitle
    }
}

@MainActor
@Observable
final class 视觉小说搜索视图模型 {
    enum Today页面状态 {
        case idle
        case loading
        case loaded
        case empty
        case failed(String)
    }

    var 搜索文本 = ""
    var 类型: 作品类型 = .visualNovel
    var 结果列表: [Today视觉小说搜索结果] = []
    var 页面状态: Today页面状态 = .loading
    var 当前页 = 1
    var 总结果数 = 0
    var 正在加载更多 = false

    private var 搜索结果提交门: Task<Void, Never>?

    func 搜索(文本: String) {
        搜索结果提交门?.cancel()

        搜索结果提交门 = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await 执行搜索(文本: 文本, 页码: 1)
        }
    }

    func 加载默认列表() {
        搜索结果提交门?.cancel()
        搜索结果提交门 = Task {
            await 执行搜索(文本: "", 页码: 1)
        }
    }

    func 加载更多页面() {
        guard !正在加载更多,
              case .loaded = 页面状态,
              结果列表.count < 总结果数 else {
            return
        }

        正在加载更多 = true
        Task {
            await 执行搜索(文本: 搜索文本, 页码: 当前页 + 1, 追加: true)
        }
    }

    private func 执行搜索(文本: String, 页码: Int, 追加: Bool = false) async {
        if !追加 {
            页面状态 = .loading
            结果列表 = []
            当前页 = 1
            总结果数 = 0
            正在加载更多 = false
        }
        guard 类型 == .visualNovel else {
            await 搜索作品(文本: 文本, 页码: 页码, 追加: 追加)
            return
        }

        do {
            struct SearchRequest: Encodable {
                enum Filter: Encodable {
                    case all
                    case search(String)

                    func encode(to encoder: Encoder) throws {
                        var container = encoder.singleValueContainer()
                        switch self {
                        case .all:
                            try container.encode([String]())
                        case let .search(query):
                            try container.encode(["search", "=", query])
                        }
                    }
                }

                let filters: Filter
                let fields: String
                let sort: String
                let reverse: Bool
                let results: Int
                let page: Int
                let count: Bool
            }

            let query = 文本.trimmingCharacters(in: .whitespacesAndNewlines)
            let fields = "id, title, image.url, titles.lang, titles.title, titles.latin, titles.official, titles.main"
            let hasQuery = !query.isEmpty

            let request = SearchRequest(
                filters: hasQuery ? .search(query) : .all,
                fields: fields,
                sort: hasQuery ? "searchrank" : "released",
                reverse: !hasQuery,
                results: 25,
                page: 页码,
                count: true
            )

            let encoder = JSONEncoder()
            let jsonData = try encoder.encode(request)

            var urlRequest = URLRequest(url: URL(string: "https://api.vndb.org/kana/vn")!)
            urlRequest.httpMethod = "POST"
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            urlRequest.httpBody = jsonData

            let (data, response) = try await URLSession.shared.data(for: urlRequest)

            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                if !追加 {
                    页面状态 = .failed("无法搜索")
                }
                正在加载更多 = false
                return
            }

            struct VNDBResponse: Decodable {
                let results: [VNDBVisualNovel]
                let count: Int?
            }

            struct VNDBVisualNovel: Decodable {
                let id: String
                let title: String
                let titles: [用户多语言标题]?
                let image: VNDBImage?
            }

            struct VNDBImage: Decodable {
                let url: String?
            }

            let decoder = JSONDecoder()
            let vndbResponse = try decoder.decode(VNDBResponse.self, from: data)

            let 新结果 = vndbResponse.results.map { vn in
                let 显示标题 = 简介翻译条目名称.偏好标题(
                    titles: vn.titles,
                    defaultTitle: vn.title
                )
                return Today视觉小说搜索结果(
                    id: 标准化视觉小说ID(vn.id),
                    title: 简介翻译条目名称.原语言标题(
                        titles: vn.titles,
                        defaultTitle: vn.title
                    ),
                    displayTitle: 显示标题.text,
                    displayIsJapanese: 显示标题.isJapanese,
                    displayLanguageCode: 显示标题.languageCode,
                    imageURL: vn.image?.url
                )
            }

            if 追加 {
                结果列表.append(contentsOf: 新结果)
                当前页 = 页码
            } else {
                结果列表 = 新结果
                当前页 = 页码
                总结果数 = vndbResponse.count ?? 新结果.count

                if 新结果.isEmpty {
                    页面状态 = .empty
                } else {
                    页面状态 = .loaded
                }
            }

            正在加载更多 = false

        } catch {
            if !追加 {
                页面状态 = .failed(error.localizedDescription)
            }
            正在加载更多 = false
        }
    }
}

extension 视觉小说搜索视图模型 {
    /// 动画、漫画与轻小说：没有关键词时列出 AniList 上的热门作品，有关键词时在各平台上搜索（不分页）。
    fileprivate func 搜索作品(文本: String, 页码: Int, 追加: Bool) async {
        let type = 类型
        let query = 文本.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let items: [作品搜索结果]
            let hasMore: Bool
            if query.isEmpty {
                let page = try await 作品聚合搜索.shared.热门(类型: type, 页码: 页码)
                items = page.结果
                hasMore = page.还有更多
            } else {
                items = await 作品聚合搜索.shared.在线搜索(query).filter { $0.类型 == type && !$0.成人内容 }
                hasMore = false
            }
            guard !Task.isCancelled, 类型 == type else { return }
            let 新结果 = items.map { item in
                let title = 标题工具.获取主标题(
                    titles: item.多语言标题,
                    defaultTitle: item.标题,
                    偏好: 标题语言(rawValue: UserDefaults.standard.string(forKey: App设置键.preferredTitleLang) ?? "") ?? .original,
                    回退: 标题语言(rawValue: UserDefaults.standard.string(forKey: App设置键.fallbackTitleLang) ?? "") ?? .original,
                    允许非官方: UserDefaults.standard.bool(forKey: App设置键.allowUnofficialTitles)
                )
                return Today视觉小说搜索结果(
                    id: item.id,
                    title: item.标题,
                    displayTitle: title.text,
                    displayIsJapanese: title.languageCode == "ja",
                    displayLanguageCode: title.languageCode,
                    imageURL: item.封面,
                    类型: type
                )
            }
            if 追加 {
                结果列表.append(contentsOf: 新结果.filter { item in !结果列表.contains { $0.id == item.id } })
            } else {
                结果列表 = 新结果
                页面状态 = 新结果.isEmpty ? .empty : .loaded
            }
            当前页 = 页码
            总结果数 = hasMore ? 结果列表.count + 1 : 结果列表.count
            正在加载更多 = false
        } catch {
            if !追加 {
                页面状态 = .failed(error.localizedDescription)
            }
            正在加载更多 = false
        }
    }
}

/// 在编辑页选好的类型里搜索作品。类型在编辑页选择，这里不再切换。
struct 视觉小说搜索页面: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var 选中的视觉小说: Today视觉小说搜索结果?
    let 类型: 作品类型
    @State private var viewModel = 视觉小说搜索视图模型()

    var body: some View {
        NavigationStack {
            List {
                switch viewModel.页面状态 {
                case .idle:
                    Section {
                        平台内容不可用视图(
                            "选择作品",
                            systemImage: "magnifyingglass",
                            description: Text("在上方输入关键词开始搜索")
                        )
                    }

                case .loading:
                    Section {
                        ForEach(0..<5, id: \.self) { _ in
                            Today视觉小说搜索加载占位行()
                        }
                        .accessibilityHidden(true)
                    } header: {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在加载…")
                        }
                        .textCase(nil)
                        .accessibilityElement(children: .combine)
                    }

                case .empty:
                    EmptyView()

                case .failed(let message):
                    Section {
                        平台内容不可用视图(
                            "无法搜索",
                            systemImage: "exclamationmark.triangle",
                            description: Text(message)
                        )
                    }

                case .loaded:
                    Section {
                        ForEach(
                            Array(viewModel.结果列表.enumerated()),
                            id: \.element.id
                        ) { index, 视觉小说 in
                            Button {
                                选中的视觉小说 = 视觉小说
                                dismiss()
                            } label: {
                                视觉小说搜索行(视觉小说: 视觉小说)
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                guard viewModel.结果列表.count > 0,
                                      index >= max(
                                        viewModel.结果列表.count
                                            - 平台列表分页.预取余量,
                                        0
                                      ) else { return }
                                if viewModel.结果列表.count < viewModel.总结果数 {
                                    viewModel.加载更多页面()
                                }
                            }
                        }
                    }

                    if viewModel.正在加载更多 {
                        Section {
                            ForEach(0..<2, id: \.self) { _ in
                                Today视觉小说搜索加载占位行()
                            }
                            .accessibilityHidden(true)
                        } header: {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("正在加载…")
                            }
                            .textCase(nil)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .平台分组列表样式()
            .overlay {
                switch viewModel.页面状态 {
                case .empty:
                    ContentUnavailableView.search
                default:
                    EmptyView()
                }
            }
            .navigationTitle("选择作品")
            .平台柔和滚动边缘(for: .top)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $viewModel.搜索文本, prompt: Text(viewModel.类型.localizedTitle))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("关闭", systemImage: "xmark")
                    }
                }
            }
            .onChange(of: viewModel.搜索文本) { _, 新值 in
                viewModel.搜索(文本: 新值)
            }
            .task {
                viewModel.类型 = 类型
                viewModel.加载默认列表()
            }
        }
    }
}

struct Today推荐视觉小说封面: View {
    let imageURL: String?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var cornerRadius: CGFloat {
        列表封面布局.圆角(horizontalSizeClass: horizontalSizeClass)
    }

    var body: some View {
        Group {
            CachedAsyncImage(
                url: imageURL.flatMap(URL.init(string:)),
                contentMode: .fill
            )
        }
        .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)
        .clipped()
        .background(Color.secondary.opacity(0.1))
        .clipShape(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }
}

struct Today视觉小说搜索加载占位行: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(
                cornerRadius: 列表封面布局.圆角(
                    horizontalSizeClass: horizontalSizeClass
                ),
                style: .continuous
            )
            .fill(Color.secondary.opacity(0.14))
            .frame(width: 列表封面布局.宽度, height: 列表封面布局.高度)

            VStack(alignment: .leading, spacing: 列表行布局.主副标题间距) {
                搜索页占位线(width: 184, height: 16, opacity: 0.14)
                搜索页占位线(width: 132, height: 12)
                搜索页占位线(width: 156, height: 10, opacity: 0.08)
                搜索页占位线(width: 104, height: 10, opacity: 0.08)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(4)
        .allowsHitTesting(false)
    }
}

func 搜索页占位线(
    width: CGFloat,
    height: CGFloat,
    opacity: Double = 0.1
) -> some View {
    RoundedRectangle(cornerRadius: height / 2, style: .continuous)
        .fill(Color.secondary.opacity(opacity))
        .frame(width: width, height: height)
}

struct 视觉小说搜索行: View {
    let 视觉小说: Today视觉小说搜索结果

    var body: some View {
        HStack(spacing: 12) {
            Today推荐视觉小说封面(imageURL: 视觉小说.imageURL)

            VStack(alignment: .leading, spacing: 4) {
                多语言列表文本(
                    文本: 视觉小说.displayTitle,
                    isJapanese: 视觉小说.displayIsJapanese,
                    语言代码: 视觉小说.displayLanguageCode,
                    层级: .主标题,
                    系统字体粗细: .semibold
                )
                .foregroundStyle(.primary)

                Text(verbatim: 视觉小说.说明)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct Today推荐编辑页面: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    let vndbAccount: VNDB账户
    let state: PaperVNToday推荐状态
    var 推荐: Today推荐项目? = nil

    @State private var 选中的视觉小说: Today视觉小说搜索结果?
    /// 新建推荐时先选类型，再在这个类型里选择作品。
    @State private var 推荐类型: 作品类型 = .visualNovel
    @State private var 填写语言: Today推荐语言 = .简体中文
    @State private var 默认语言: Today推荐语言 = .简体中文
    @State private var 标题: [Today推荐语言: String] = [:]
    @State private var 描述: [Today推荐语言: String] = [:]
    @State private var 已初始化 = false
    @State private var 显示搜索页面 = false
    @State private var 正在提交 = false
    @State private var 显示错误 = false
    @State private var 错误: PaperVNToday推荐服务.ServiceError?
    @State private var 显示隐私政策 = false
    @State private var 正在检查隐私政策 = false

    private var 可选类型: [作品类型] {
        [作品类型.visualNovel, .anime, .manga, .lightNovel]
    }

    var 可以提交: Bool {
        guard 已初始化, 选中的视觉小说 != nil, !已填写语言.isEmpty else { return false }
        return 已填写语言.allSatisfy {
            !已整理标题($0).isEmpty && !已整理描述($0).isEmpty
        }
    }

    private var 已填写语言: [Today推荐语言] {
        Today推荐语言.allCases.filter {
            !已整理标题($0).isEmpty || !已整理描述($0).isEmpty
        }
    }

    private var 提交默认语言: Today推荐语言 {
        if 已填写语言.contains(默认语言) { return 默认语言 }
        if 已填写语言.contains(填写语言) { return 填写语言 }
        return 已填写语言.first ?? 默认语言
    }

    private var 提交内容: Today推荐多语言内容 {
        var titles: [String: String] = [:]
        var descriptions: [String: String] = [:]
        for language in 已填写语言 {
            titles[language.rawValue] = 已整理标题(language)
            descriptions[language.rawValue] = 已整理描述(language)
        }
        titles["default"] = 已整理标题(提交默认语言)
        descriptions["default"] = 已整理描述(提交默认语言)
        return Today推荐多语言内容(description: titles, introduction: descriptions)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("昵称") {
                        Text(vndbAccount.用户名)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    if 推荐 == nil, 可选类型.count > 1 {
                        Picker(selection: $推荐类型) {
                            ForEach(可选类型) { type in
                                Label(type.localizedTitle, systemImage: type.symbolName).tag(type)
                            }
                        } label: {
                            Text("类型")
                        } currentValueLabel: {
                            // 当前值只显示文字：系统会把图标与文字挤在一起，间距无法调整；图标留在菜单选项与“选择作品”上
                            Text(推荐类型.localizedTitle)
                        }
                        .pickerStyle(.automatic)
                        .onChange(of: 推荐类型) { _, type in
                            // 换了类型，已选的其他类型的作品不再适用
                            if 选中的视觉小说?.类型 != type { 选中的视觉小说 = nil }
                        }
                    }

                    if let vn = 选中的视觉小说 {
                        Button {
                            guard 推荐 == nil else { return }
                            显示搜索页面 = true
                        } label: {
                            HStack {
                                Today推荐视觉小说封面(imageURL: vn.imageURL)

                                VStack(alignment: .leading, spacing: 4) {
                                    多语言列表文本(
                                        文本: vn.displayTitle,
                                        isJapanese: vn.displayIsJapanese,
                                        语言代码: vn.displayLanguageCode,
                                        层级: .主标题,
                                        系统字体粗细: .semibold
                                    )
                                    Text(verbatim: vn.说明)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if 推荐 == nil {
                                    Image(systemName: "chevron.right")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .disabled(推荐 != nil)
                    } else {
                        Button {
                            显示搜索页面 = true
                        } label: {
                            Label("选择作品", systemImage: 推荐类型.symbolName)
                                .foregroundStyle(.primary)
                        }
                        .contentShape(Rectangle())
                    }
                } header: {
                    Text("作品")
                }

                Section {
                    TextField("", text: Binding(
                        get: { 标题[填写语言] ?? "" },
                        set: { 标题[填写语言] = $0 }
                    ), axis: .vertical)
                        .lineLimit(1...4)
                } header: {
                    Text("推广文本")
                }

                Section {
                    TextField("介绍视觉小说或你想说的话…", text: Binding(
                        get: { 描述[填写语言] ?? "" },
                        set: { 描述[填写语言] = $0 }
                    ), axis: .vertical)
                        .lineLimit(5...10)
                } header: {
                    Text("描述")
                } footer: {
                    Text("")
                }

                if !已整理描述(填写语言).isEmpty {
                    Section {
                        Today推荐正文(
                            description: 已整理描述(填写语言),
                            author: 推荐?.nickname ?? vndbAccount.用户名
                        )
                    } header: {
                        Text("预览")
                    }
                }

                if let 推荐, 推荐.status != .canceled {
                    Section {
                        Text("修改后的推荐将重新等待审核。")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(正在提交 || 正在检查隐私政策)
            .navigationTitle(推荐 == nil ? "新建推荐" : "编辑推荐")
            .平台柔和滚动边缘(for: .top)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("取消", systemImage: "xmark")
                    }
                    .disabled(正在提交 || 正在检查隐私政策)
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        ForEach(Today推荐语言.allCases) { language in
                            Button {
                                填写语言 = language
                            } label: {
                                HStack {
                                    Text(verbatim: language.name)
                                    if 填写语言 == language {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "globe")
                    }
                    .accessibilityLabel("填写语言")
                    .accessibilityHint("可选择任意语言填写，也可填写多种语言")
                    .disabled(正在提交 || 正在检查隐私政策)

                    if 正在提交 || 正在检查隐私政策 {
                        ProgressView()
                    } else {
                        Button {
                            if 推荐 == nil {
                                提交推荐()
                            } else {
                                执行编辑()
                            }
                        } label: {
                            Image(systemName: "arrow.up")
                        }
                        .液态玻璃醒目按钮(in: Circle())
                        .buttonBorderShape(.circle)
                        .tint(.blue)
                        .disabled(!可以提交)
                        .accessibilityLabel(推荐 == nil ? "提交推荐" : "保存推荐")
                    }
                }
            }
        }
        .interactiveDismissDisabled(正在提交 || 正在检查隐私政策)
        .task {
            初始化草稿()
        }
        .sheet(isPresented: $显示搜索页面) {
            视觉小说搜索页面(选中的视觉小说: $选中的视觉小说, 类型: 推荐类型)
                .presentationDetents([.fraction(0.98)])
        }
        .alert(错误?.alertTitle ?? "错误", isPresented: $显示错误) {
            Button("好") {
                显示错误 = false
                错误 = nil
            }
        } message: {
            if let error = 错误 {
                Text(error.alertMessage)
            }
        }
        .alert("需要同意新增的隐私政策与服务条款", isPresented: $显示隐私政策) {
            Button("同意") {
                显示隐私政策 = false
                记录同意并提交()
            }
            Button("取消", role: .cancel) {
                显示隐私政策 = false
                正在提交 = false
            }
        } message: {
            Text("用于提交的VNDB ID将被记录以防止滥用行为。用户提交的作品、标题、描述与用户名在通过后将向所有用户展示，开发者可能出于PaperVN的需要对内容进行适当修改。\n\n每个VNDB ID每日最多提交5个推荐，7天内不可重复推荐相同作品。")
        }
    }

    private func 已整理标题(_ language: Today推荐语言) -> String {
        (标题[language] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func 已整理描述(_ language: Today推荐语言) -> String {
        (描述[language] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func 初始化草稿() {
        guard !已初始化 else { return }
        let interfaceLanguage = Today推荐语言.当前语言(locale)
        默认语言 = 推荐?.defaultLanguage.flatMap(Today推荐语言.init(rawValue:)) ?? interfaceLanguage
        填写语言 = interfaceLanguage
        if let 推荐 {
            let cachedDetail = VNDB服务.shared.loadCachedVNDetail(vnID: 推荐.vnID)
            // 没有缓存详情时 titles 为空，标题工具会按文字内容判断是否使用日文字体。
            let 显示标题 = 简介翻译条目名称.偏好标题(
                titles: cachedDetail?.titles,
                defaultTitle: cachedDetail?.title ?? 推荐.vnTitle
            )
            选中的视觉小说 = Today视觉小说搜索结果(
                id: 推荐.vnID,
                title: 推荐.vnTitle,
                displayTitle: 显示标题.text,
                displayIsJapanese: 显示标题.isJapanese,
                displayLanguageCode: 显示标题.languageCode,
                imageURL: 推荐.visualNovelImage,
                类型: 作品搜索结果.解析(推荐.vnID)?.类型 ?? .visualNovel
            )
            if let translations = 推荐.submissionTranslations {
                for language in Today推荐语言.allCases {
                    标题[language] = translations.description[language.rawValue]
                    描述[language] = translations.introduction[language.rawValue]
                }
                if 已填写语言.isEmpty {
                    标题[默认语言] = translations.description["default"] ?? 推荐.title ?? 推荐.vnTitle
                    描述[默认语言] = translations.introduction["default"] ?? 推荐.description
                }
            } else {
                标题[默认语言] = 推荐.title ?? 推荐.vnTitle
                描述[默认语言] = 推荐.description
            }
            if !已填写语言.contains(填写语言) {
                填写语言 = 已填写语言.contains(默认语言) ? 默认语言 : 已填写语言.first ?? 默认语言
            }
        }
        if let type = 选中的视觉小说?.类型 {
            推荐类型 = type
        } else if let first = 可选类型.first, !可选类型.contains(推荐类型) {
            推荐类型 = first
        }
        已初始化 = true
    }

    private func 执行编辑() {
        guard 可以提交, let 推荐 else { return }
        正在提交 = true
        let content = 提交内容
        let language = 提交默认语言.rawValue
        Task {
            do {
                try await PaperVNToday推荐服务().编辑推荐(
                    vndbID: vndbAccount.用户ID,
                    submissionNumber: 推荐.submissionNumber,
                    defaultLanguage: language,
                    translations: content
                )
                await state.加载推荐列表(vndbID: vndbAccount.用户ID)
                正在提交 = false
                dismiss()
            } catch let error as PaperVNToday推荐服务.ServiceError {
                正在提交 = false
                错误 = error
                显示错误 = true
            } catch {
                正在提交 = false
                错误 = .invalidData
                显示错误 = true
            }
        }
    }

    private func 记录同意并提交() {
        Task { @MainActor in
            do {
                let service = PaperVNToday推荐服务()
                try await service.记录隐私政策同意(vndbID: vndbAccount.用户ID)
                执行提交()
            } catch let serviceError as PaperVNToday推荐服务.ServiceError {
                正在提交 = false
                错误 = serviceError
                显示错误 = true
            } catch {
                正在提交 = false
                错误 = .invalidData
                显示错误 = true
            }
        }
    }

    private func 提交推荐() {
        guard 可以提交, 选中的视觉小说 != nil else { return }
        正在提交 = true
        正在检查隐私政策 = true

        Task {
            do {
                let service = PaperVNToday推荐服务()
                guard let vn = 选中的视觉小说 else {
                    正在检查隐私政策 = false
                    正在提交 = false
                    return
                }

                _ = try await service.检查提交资格(
                    vndbID: vndbAccount.用户ID,
                    vnID: vn.id
                )

                let needsConsent = try await service.检查是否需要同意隐私政策(vndbID: vndbAccount.用户ID)
                正在检查隐私政策 = false

                if needsConsent {
                    显示隐私政策 = true
                } else {
                    执行提交()
                }
            } catch let serviceError as PaperVNToday推荐服务.ServiceError {
                正在检查隐私政策 = false
                正在提交 = false
                错误 = serviceError
                显示错误 = true
            } catch {
                正在检查隐私政策 = false
                正在提交 = false
                错误 = .invalidData
                显示错误 = true
            }
        }
    }

    private func 执行提交() {
        guard let vn = 选中的视觉小说 else { return }

        Task {
            do {
                let service = PaperVNToday推荐服务()
                let warning = try await service.提交推荐(
                    vndbID: vndbAccount.用户ID,
                    vndbUsername: vndbAccount.用户名,
                    vnID: vn.id,
                    vnTitle: vn.title,
                    imageURL: vn.类型 == .visualNovel ? nil : vn.imageURL,
                    description: 已整理描述(提交默认语言),
                    title: 已整理标题(提交默认语言),
                    defaultLanguage: 提交默认语言.rawValue,
                    translations: 提交内容
                )

                await state.加载推荐列表(vndbID: vndbAccount.用户ID)
                正在提交 = false
                if let warning {
                    错误 = .duplicateRejected(message: warning.message)
                    显示错误 = true
                } else {
                    dismiss()
                }
            } catch let error as PaperVNToday推荐服务.ServiceError {
                正在提交 = false
                错误 = error
                显示错误 = true
            } catch {
                正在提交 = false
                错误 = .invalidData
                显示错误 = true
            }
        }
    }
}

