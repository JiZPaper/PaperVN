#if canImport(Siglus)
import Foundation
import Observation
import Siglus

/// RealLive、AVG32、UK2 的视觉小说，由 siglus_rs（MPL-2.0）运行。
/// 这几个引擎不画 Metal，每帧给一张 RGBA 图，由这里显示并转发点按和按键。
@MainActor
@Observable
final class 帧缓冲游戏控制 {
    let 游戏目录: URL
    let 引擎: String
    private(set) var 已结束 = false
    private(set) var 错误: String?
    var 快进 = false {
        didSet {
            guard 快进 != oldValue, let handle else { return }
            game_fb_key(handle, 按键.ctrl, 快进 ? 1 : 0)
        }
    }
    var 暂停中 = false
    var handle: OpaquePointer?

    /// game_fb_key 的按键编号
    private enum 按键 {
        static let esc: UInt32 = 2
        static let ctrl: UInt32 = 14
    }

    init(游戏目录: URL, 引擎: String) {
        self.游戏目录 = 游戏目录
        self.引擎 = 引擎
    }

    /// 和右键一样打开游戏自己的系统菜单
    func 打开菜单() {
        guard let handle else { return }
        game_fb_key(handle, 按键.esc, 1)
        game_fb_key(handle, 按键.esc, 0)
    }

    func 辅助点按() {
        guard let handle else { return }
        game_fb_pointer_button(handle, 1, 1)
        game_fb_pointer_button(handle, 1, 0)
    }

    func 暂停(_ paused: Bool) { 暂停中 = paused }

    func 打开() {
        guard handle == nil, 错误 == nil else { return }
        // 这几个引擎默认找桌面系统的字体路径，iOS 上要明确给一个
        _ = 视觉小说运行资源.字体文件.path.withCString { game_add_font_file($0) }
        var failure: UnsafeMutablePointer<CChar>?
        handle = 游戏目录.path.withCString { root in
            引擎.withCString { engine in game_fb_open(root, engine, nil, &failure) }
        }
        if handle == nil {
            let detail = failure.map { String(cString: $0) } ?? ""
            if let failure { game_string_free(failure) }
            错误 = String(format: String(localized: "无法运行此视觉小说：%@"), detail)
        }
    }

    func 结束() { 已结束 = true }

    func 关闭() {
        guard let handle else { return }
        self.handle = nil
        game_fb_close(handle)
    }
}

/// siglus_rs 把存档写到游戏目录下的 savedata_rs。不写进用户的游戏文件夹：
/// 在 PaperVN 的数据文件夹里用符号链接映射游戏文件，存档就留在 App 里。
nonisolated enum 帧缓冲项目目录 {
    static func 准备(游戏根目录 root: URL, 数据文件夹: URL) throws -> URL {
        let manager = FileManager.default
        let mapped = 数据文件夹.appending(path: "帧缓冲游戏", directoryHint: .isDirectory)
        try manager.createDirectory(at: mapped, withIntermediateDirectories: true)
        for name in try manager.contentsOfDirectory(atPath: mapped.path) where name != "savedata_rs" {
            try? manager.removeItem(at: mapped.appending(path: name))
        }
        for entry in try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            guard entry.lastPathComponent.lowercased() != "savedata_rs" else { continue }
            try manager.createSymbolicLink(at: mapped.appending(path: entry.lastPathComponent), withDestinationURL: entry)
        }
        return mapped
    }
}

/// 用 siglus_rs 的判断区分 RealLive、AVG32 和 UK2：只看文件名分不清
nonisolated enum 帧缓冲引擎识别 {
    static func 引擎(_ url: URL) -> 视觉小说引擎? {
        guard let pointer = url.path.withCString({ game_probe_json($0, nil, nil) }) else { return nil }
        defer { game_string_free(pointer) }
        guard let object = try? JSONSerialization.jsonObject(with: Data(String(cString: pointer).utf8)) as? [String: Any],
              let engine = object["engine"] as? String else { return nil }
        switch engine {
        case "reallive": return .realLive
        case "avg32": return .avg32
        case "uk2": return .uk2
        default: return nil
        }
    }
}
#else
import Foundation

/// 这个平台上没有 siglus_rs，只能按文件名猜成 RealLive。
nonisolated enum 帧缓冲引擎识别 {
    static func 引擎(_ url: URL) -> 视觉小说引擎? { nil }
}
#endif
