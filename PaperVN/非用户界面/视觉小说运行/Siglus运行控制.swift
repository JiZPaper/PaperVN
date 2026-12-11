#if canImport(Siglus)
import Foundation
import Observation
import Siglus

/// SiglusEngine 的视觉小说，由 siglus_rs（MPL-2.0）运行。
/// siglus_rs 用 wgpu 画在 CAMetalLayer 上，所以画面只能包一个 UIView（Mac 上是 NSView）；其余界面都在 SwiftUI 里。
@MainActor
@Observable
final class Siglus运行控制 {
    /// 游戏弹出的系统对话框（例如“要结束游戏吗？”），由 SwiftUI 显示
    struct 系统对话框: Identifiable {
        let id: UInt64
        let 类型: Int32
        let 标题: String
        let 内容: String
    }

    let 项目目录: URL
    private(set) var 已结束 = false
    private(set) var 错误: String?
    var 对话框: 系统对话框?
    var 快进 = false {
        didSet {
            guard 快进 != oldValue else { return }
            // Siglus 按住 Ctrl 快进
            if 快进 { 视图?.按下(0x11) } else { 视图?.松开(0x11) }
        }
    }

    weak var 视图: (any Siglus画面接口)?

    init(项目目录: URL) {
        self.项目目录 = 项目目录
    }

    /// 和右键一样打开游戏自己的系统菜单（保存、加载、设置、历史记录都在里面）
    func 打开菜单() {
        视图?.按下(0x1B)
        视图?.松开(0x1B)
    }

    func 暂停(_ paused: Bool) {
        视图?.暂停 = paused
    }

    /// 类型 0：好；1：好/取消；2：是/否；3：是/否/取消。值是按钮的序号。
    func 回答(_ value: Int64) {
        guard let dialog = 对话框 else { return }
        对话框 = nil
        视图?.回答(dialog.id, value)
    }

    func 结束() { 已结束 = true }
    func 出错(_ message: String) { 错误 = message }

    /// 脚本用了游戏自己的密钥、文件夹里又没有可用的 key.toml 时（需要适配模拟器的版本），
    /// siglus_ios_create 会在主线程上暴力推算十几分钟以上，这时不运行。
    nonisolated static func 检查密钥(_ project: URL) throws {
        switch project.path.withCString({ papervn_siglus_key_status($0) }) {
        case 0: return
        case 1: throw 视觉小说运行错误.无法读取(String(localized: "此视觉小说的脚本已加密，PaperVN无法读取。"))
        default: throw 视觉小说运行错误.无法读取(String(localized: "无法读取此视觉小说的脚本。"))
        }
    }
}

/// 画面视图（iOS 的 UIView、Mac 的 NSView）给运行控制用的操作
@MainActor
protocol Siglus画面接口: AnyObject {
    var 暂停: Bool { get set }
    func 按下(_ code: Int32)
    func 松开(_ code: Int32)
    func 回答(_ id: UInt64, _ value: Int64)
}
#endif
