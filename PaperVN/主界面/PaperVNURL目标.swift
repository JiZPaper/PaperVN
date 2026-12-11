import Foundation
import Combine
import SwiftUI

@ViewBuilder
func PaperVNURLDestination(
    _ route: PaperVNURLRoute,
    auth: 用户登录
) -> some View {
    switch route {
    case .visualNovel(let id):
        视觉小说详情(vnID: id, auth: auth)
    case .character(let id):
        角色详情(
            characterID: id,
            auth: auth,
            initialName: id
        )
    case .work(let target):
        作品详情(目标: target)
    case .today:
        EmptyView()
    }
}
