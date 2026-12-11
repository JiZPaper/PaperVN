#if canImport(Siglus)
import AppKit
import Siglus
import SwiftUI

/// RealLive、AVG32、UK2 的画面：siglus_rs 每帧给一张 RGBA 图，这里显示并转发鼠标和键盘。
struct Mac帧缓冲画面: NSViewRepresentable {
    let 控制: 帧缓冲游戏控制

    func makeNSView(context: Context) -> Mac帧缓冲画面视图 { Mac帧缓冲画面视图(控制: 控制) }
    func updateNSView(_ nsView: Mac帧缓冲画面视图, context: Context) {}
    static func dismantleNSView(_ nsView: Mac帧缓冲画面视图, coordinator: ()) { nsView.停止() }
}

final class Mac帧缓冲画面视图: Mac游戏画面视图 {
    private let 控制: 帧缓冲游戏控制
    private var 画面循环: CADisplayLink?
    private var 上一帧: CFTimeInterval?
    private var 画面尺寸 = CGSize.zero

    init(控制: 帧缓冲游戏控制) {
        self.控制 = 控制
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.contentsGravity = .resizeAspect
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, 画面循环 == nil else { return }
        控制.打开()
        let link = displayLink(target: self, selector: #selector(下一帧(_:)))
        link.add(to: .main, forMode: .common)
        画面循环 = link
    }

    func 停止() {
        画面循环?.invalidate()
        画面循环 = nil
        控制.关闭()
    }

    @objc private func 下一帧(_ link: CADisplayLink) {
        guard let handle = 控制.handle else { return }
        let now = link.timestamp
        defer { 上一帧 = now }
        guard !控制.暂停中 else { return }
        let elapsed = 上一帧.map { now - $0 } ?? 0
        if game_fb_step(handle, UInt32(min(elapsed, 0.25) * 1000)) != 0 {
            画面循环?.invalidate()
            画面循环 = nil
            控制.结束()
            return
        }
        var width: UInt32 = 0, height: UInt32 = 0
        guard let pixels = game_fb_frame(handle, &width, &height), width > 0, height > 0,
              let data = CFDataCreate(nil, pixels, Int(width) * Int(height) * 4),
              let provider = CGDataProvider(data: data),
              let image = CGImage(
                width: Int(width), height: Int(height), bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: Int(width) * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else { return }
        画面尺寸 = CGSize(width: Int(width), height: Int(height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = image
        CATransaction.commit()
        // 游戏自己画光标时隐藏系统光标
        if game_fb_cursor_visible(handle) == 0 { NSCursor.setHiddenUntilMouseMoves(true) }
    }

    private func 发送位置(_ point: CGPoint) {
        guard let handle = 控制.handle,
              let point = Self.换算(point, 视图: bounds.size, 画面: 画面尺寸) else { return }
        game_fb_pointer_move(handle, Int32(point.x), Int32(point.y))
    }

    override func 鼠标移动(_ point: CGPoint) { 发送位置(point) }

    override func 鼠标按键(_ button: Int, 按下: Bool, _ point: CGPoint) {
        guard let handle = 控制.handle, button < 2 else { return }
        if 按下, button == 0, 控制.快进 { 控制.快进 = false }
        发送位置(point)
        game_fb_pointer_button(handle, Int32(button), 按下 ? 1 : 0)
    }

    override func 滚轮(_ 格数: Int) {
        guard let handle = 控制.handle else { return }
        game_fb_wheel(handle, 格数 > 0 ? 1 : 0)
    }

    override func 按键(_ key: Mac游戏按键, 按下: Bool) {
        guard let handle = 控制.handle else { return }
        let code: UInt32? = switch key {
        case .回车: 1
        case .退出: 2
        case .空格: 3
        case .上: 4
        case .下: 5
        case .左: 6
        case .右: 7
        case .上页: 8
        case .下页: 9
        case .起始: 10
        case .结尾: 11
        case .退格: 12
        case .制表: 13
        case .控制: 14
        case .上档: 15
        case .功能(let number): 0x100 + UInt32(number)
        case .字母(let character): character.lowercased().unicodeScalars.first.map { 0x10000 + $0.value }
        case .数字(let digit): 0x10000 + 0x30 + UInt32(digit)
        default: nil
        }
        guard let code else { return }
        game_fb_key(handle, code, 按下 ? 1 : 0)
    }
}
#endif
