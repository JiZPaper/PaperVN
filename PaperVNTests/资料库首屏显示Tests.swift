import Foundation
import Testing
@testable import PaperVN

@MainActor
struct 资料库首屏显示Tests {
    @Test func 已有缓存VNDB用户ID或Paper账户时不阻塞冷启动读取本地资料库() {
        #expect(!App生命周期共用.需要等待会话恢复确定资料库所有者(恢复会话中: true, vndbUserID: "u12345"))
        #expect(!App生命周期共用.需要等待会话恢复确定资料库所有者(恢复会话中: true, vndbUserID: "", paperAccountID: "acc_1"))
        #expect(App生命周期共用.需要等待会话恢复确定资料库所有者(恢复会话中: true, vndbUserID: ""))
        #expect(App生命周期共用.需要等待会话恢复确定资料库所有者(恢复会话中: true, vndbUserID: "", paperAccountID: ""))
        #expect(!App生命周期共用.需要等待会话恢复确定资料库所有者(恢复会话中: false, vndbUserID: ""))
    }

    #if os(iOS)
    @Test func 列表缓存首次读取即同步命中并在键不变时复用() {
        let 缓存 = 资料库列表缓存()
        var 计算次数 = 0
        let 键1 = 资料库列表快照键(
            修订号: 1,
            类型: .visualNovel,
            状态: nil,
            标签IDs: [],
            仅未下载完: false,
            合并特别篇: false,
            分开未发行: false,
            排序: 资料库排序选择(),
            偏好语言: .original,
            回退语言: .original,
            允许非官方标题: false
        )
        let 键2 = 资料库列表快照键(
            修订号: 2,
            类型: .visualNovel,
            状态: nil,
            标签IDs: [],
            仅未下载完: false,
            合并特别篇: false,
            分开未发行: false,
            排序: 资料库排序选择(),
            偏好语言: .original,
            回退语言: .original,
            允许非官方标题: false
        )
        let 示例条目 = 本地资料库条目(id: "mal-anime:1", 类型: .anime, 平台ID: [.myAnimeList: "1"], 标题: "示例", 加入时间: nil)

        let 首次 = 缓存.获取(键: 键1) {
            计算次数 += 1
            return 资料库列表快照(otherEntries: [示例条目])
        }
        #expect(首次.有作品)
        #expect(计算次数 == 1)

        let 复用 = 缓存.获取(键: 键1) {
            计算次数 += 1
            return 资料库列表快照()
        }
        #expect(复用.有作品)
        #expect(计算次数 == 1)

        let 更新后 = 缓存.获取(键: 键2) {
            计算次数 += 1
            return 资料库列表快照(otherEntries: [示例条目, 示例条目])
        }
        #expect(更新后.otherEntries.count == 2)
        #expect(计算次数 == 2)
    }
    #endif

    @Test func 占位判定避免闪现无作品且空筛选立即显示空状态() {
        // 已有作品时绝不显示占位
        #expect(!资料库占位判定.应显示占位(
            有作品: true,
            恢复会话中: true,
            本地已载入: false,
            本地全部为空: false,
            当前类型本地为空: false,
            正在自动载入: true,
            待首次自动载入: true,
            当前类型正在同步: true
        ))

        // 本地尚未读完时显示占位
        #expect(资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: false,
            本地全部为空: true,
            当前类型本地为空: true,
            正在自动载入: false,
            待首次自动载入: false,
            当前类型正在同步: false
        ))

        // 本地为空且尚未完成首次自动同步（含 Paper Cloud / Bangumi 阶段）时保持占位，不先闪“无作品”
        #expect(资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: true,
            本地全部为空: true,
            当前类型本地为空: true,
            正在自动载入: true,
            待首次自动载入: false,
            当前类型正在同步: false
        ))
        #expect(资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: true,
            本地全部为空: true,
            当前类型本地为空: true,
            正在自动载入: false,
            待首次自动载入: true,
            当前类型正在同步: false
        ))

        // 首次自动同步结束后依然为空，才显示“无作品”
        #expect(!资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: true,
            本地全部为空: true,
            当前类型本地为空: true,
            正在自动载入: false,
            待首次自动载入: false,
            当前类型正在同步: false
        ))

        // 资料库本身有当前类型的作品，只是用户切到了空的状态筛选（如“搁置”）：不显示占位
        #expect(!资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: true,
            本地全部为空: false,
            当前类型本地为空: false,
            正在自动载入: true,
            待首次自动载入: false,
            当前类型正在同步: true
        ))

        // 当前类型在本地为空，但资料库里已有其他类型作品：首次自动载入、云端同步、对应平台同步期间都应保持占位，不闪“无作品”
        #expect(资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: true,
            本地全部为空: false,
            当前类型本地为空: true,
            正在自动载入: true,
            待首次自动载入: false,
            当前类型正在同步: false
        ))
        #expect(资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: true,
            本地全部为空: false,
            当前类型本地为空: true,
            正在自动载入: false,
            待首次自动载入: true,
            当前类型正在同步: false
        ))
        #expect(资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: true,
            本地全部为空: false,
            当前类型本地为空: true,
            正在自动载入: false,
            待首次自动载入: false,
            当前类型正在同步: false,
            云端正在同步: true
        ))
        #expect(资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: true,
            本地全部为空: false,
            当前类型本地为空: true,
            正在自动载入: false,
            待首次自动载入: false,
            当前类型正在同步: true
        ))
        #expect(!资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: true,
            本地全部为空: false,
            当前类型本地为空: true,
            正在自动载入: false,
            待首次自动载入: false,
            当前类型正在同步: false
        ))

        // 本地读取失败时不再停留在无限占位，交由错误态提示重试
        #expect(!资料库占位判定.应显示占位(
            有作品: false,
            恢复会话中: false,
            本地已载入: true,
            本地全部为空: true,
            当前类型本地为空: true,
            正在自动载入: false,
            待首次自动载入: true,
            当前类型正在同步: false,
            云端正在同步: false,
            本地载入失败: true
        ))
    }

    @Test func 同步中平台与类型判定覆盖Bangumi视觉小说导入() {
        let sync = PaperVNSync中心.shared
        let active = PaperVNSync中心.同步中平台([
            .vndb: .init(平台: .vndb, 标题: "VNDB", 状态: .进行中(已完成: 0, 总数: nil)),
            .myAnimeList: .init(平台: .myAnimeList, 标题: "MAL", 状态: .完成(.now)),
        ])
        #expect(active == [.vndb])
        #expect(sync.正在同步(类型: .visualNovel, 同步中平台: active))
        #expect(!sync.正在同步(类型: .anime, 同步中平台: active))

        sync.开始导入Bangumi视觉小说占位()
        #expect(sync.正在导入Bangumi视觉小说)
        #expect(sync.正在同步(类型: .visualNovel, 同步中平台: []))
        sync.结束导入Bangumi视觉小说占位()
        #expect(!sync.正在导入Bangumi视觉小说)
    }
}
