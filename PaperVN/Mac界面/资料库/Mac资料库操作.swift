import SwiftUI

/// 资料库里的快捷操作（右键菜单、详情页的状态菜单）。视觉小说走 VNDB服务（没登录 VNDB 时写进本地资料库），
/// 其他类型走 PaperVN Sync，规则和 iOS 相同。
@MainActor
enum Mac资料库操作 {
    static func 修改状态(_ entry: 本地资料库条目, 为 status: 资料库状态, token: String) async throws {
        if entry.类型 == .visualNovel, let vnID = entry.vndb?.id ?? entry.平台ID[.vndb] {
            try await 修改视觉小说状态(vnID: vnID, 为: status.用户列表筛选, 现有标签: entry.vndb?.labels ?? [], token: token)
        } else {
            try await PaperVNSync中心.shared.修改(entry, 状态: status)
        }
    }

    static func 修改视觉小说状态(vnID: String, 为 status: 用户列表筛选, 现有标签: [用户列表项目.用户列表标签], token: String) async throws {
        try await VNDB服务.shared.updateUserStatus(token: token, vnID: vnID, status: status, existingLabels: 现有标签)
        NotificationCenter.default.post(name: .paperVNLibraryDidChange, object: vnID)
    }

    static func 删除(_ entry: 本地资料库条目, token: String) async throws {
        if entry.类型 == .visualNovel, let vnID = entry.vndb?.id ?? entry.平台ID[.vndb] {
            try await VNDB服务.shared.deleteUserListEntry(token: token, vnID: vnID)
        } else {
            try await PaperVNSync中心.shared.删除(entry)
        }
    }

    /// 修改进度（动画的话数、漫画轻小说的话数）
    static func 修改进度(_ entry: 本地资料库条目, 为 progress: Int) async throws {
        try await PaperVNSync中心.shared.修改(entry, 进度: progress)
    }
}

extension 资料库状态 {
    /// 菜单里的图标
    var symbolName: String { 用户列表筛选.symbolName }
}
