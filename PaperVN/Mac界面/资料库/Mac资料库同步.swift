import Combine
import SwiftUI

/// 资料库的同步，顺序和 iOS 资料库页面的 loadList 相同：
/// 先从 Paper Cloud 取回其他设备的更改，再导入 Bangumi 的视觉小说、写入并导入 VNDB，读取 PotatoVN、同步其他平台，
/// 最后把结果上传到 Paper Cloud。Mac 上在资料库所有者确定后自动执行一次，也可以用“刷新”（⌘R）手动执行。
@MainActor
final class Mac资料库同步: ObservableObject {
    static let shared = Mac资料库同步()

    @Published private(set) var 正在同步 = false
    @Published private(set) var 错误: String?
    /// 最近一次已完成同步的资料库所有者，用来区分“本地为空仍在等首次同步”与“同步后确实无作品”。
    @Published private(set) var 已同步所有者: String?
    private var 已自动同步: String?
    private var 当前同步任务: Task<Bool, Never>?

    /// 同一个账户组合只自动同步一次；若上一轮同步还在进行，等它结束后再按最新身份决定是否补同步。
    func 自动同步(auth: 用户登录, 身份: String) async {
        guard !auth.isRestoringSession, 本地资料库.shared.所有者 != nil else { return }
        if let current = 当前同步任务 {
            _ = await current.value
            guard !Task.isCancelled else { return }
        }
        guard !auth.isRestoringSession, 本地资料库.shared.所有者 != nil else { return }
        guard 已自动同步 != 身份 else { return }
        let completed = await 同步(auth: auth, forceRefresh: false)
        if completed, !Task.isCancelled {
            已自动同步 = 身份
        }
    }

    @discardableResult
    func 同步(auth: 用户登录, forceRefresh: Bool) async -> Bool {
        let library = 本地资料库.shared
        guard !auth.isRestoringSession, let owner = library.所有者 else { return false }
        if let current = 当前同步任务 {
            return await current.value
        }
        let task = Task<Bool, Never> { @MainActor in
            正在同步 = true
            错误 = nil
            var succeeded = false
            defer {
                正在同步 = false
                if succeeded, library.所有者 == owner { 已同步所有者 = owner }
            }
            await library.等待载入()
            guard library.所有者 == owner, !library.载入失败 else { return false }
            let sync = PaperVNSync中心.shared
            await PaperAccount账户.shared.同步资料库()
            await sync.导入Bangumi视觉小说()
            if auth.isLoggedIn, !auth.token.isEmpty, !auth.userID.isEmpty {
                await sync.从VNDB导入(token: auth.token, userID: auth.userID, forceRefresh: forceRefresh)
                if case let .失败(message) = sync.任务[.vndb]?.状态, library.条目.isEmpty {
                    错误 = message
                }
            }
            await sync.同步PotatoVN()
            await sync.同步动画漫画()
            await PaperAccount账户.shared.同步资料库()
            let items = library.条目.compactMap(\.vndb)
            VNDB服务.shared.prefetchRecentlyChanged(items)
            succeeded = !library.载入失败
            return succeeded
        }
        当前同步任务 = task
        let result = await task.value
        if 当前同步任务 == task { 当前同步任务 = nil }
        return result
    }
}
