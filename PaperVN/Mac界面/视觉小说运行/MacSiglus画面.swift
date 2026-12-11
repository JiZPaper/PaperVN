#if canImport(Siglus)
import AppKit
import Siglus
import SwiftUI

/// SiglusEngine 的画面。siglus_rs 用 wgpu 画在 CAMetalLayer 上，Mac 上接口和 iOS 相同（PaperVNSiglus 的 mac_host.rs），
/// 触摸换成鼠标、触控板和键盘。
struct MacSiglus画面: NSViewRepresentable {
    let 控制: Siglus运行控制

    func makeNSView(context: Context) -> MacSiglus画面视图 {
        let view = MacSiglus画面视图(控制: 控制)
        控制.视图 = view
        return view
    }

    func updateNSView(_ nsView: MacSiglus画面视图, context: Context) {}

    static func dismantleNSView(_ nsView: MacSiglus画面视图, coordinator: ()) {
        nsView.销毁()
    }
}

final class MacSiglus画面视图: Mac游戏画面视图, Siglus画面接口 {
    private weak var 控制: Siglus运行控制?
    private let 项目目录: String
    private var handle: UnsafeMutableRawPointer?
    private var 画面循环: CADisplayLink?
    private var 上一帧: CFTimeInterval?
    private var 画面像素 = (0 as UInt32, 0 as UInt32)
    private var 逻辑尺寸 = CGSize(width: 1280, height: 720)
    /// 游戏画面在视图里的位置（点），鼠标坐标按它换算
    private var 画面范围 = CGRect.zero
    var 暂停 = false {
        didSet { 上一帧 = nil }
    }

    init(控制: Siglus运行控制) {
        self.控制 = 控制
        项目目录 = 控制.项目目录.path
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    required init?(coder: NSCoder) { fatalError() }

    override func makeBackingLayer() -> CALayer {
        let layer = CAMetalLayer()
        layer.backgroundColor = NSColor.black.cgColor
        layer.isOpaque = true
        return layer
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            画面循环?.invalidate()
            画面循环 = nil
        } else if 画面循环 == nil {
            let link = displayLink(target: self, selector: #selector(下一帧(_:)))
            link.add(to: .main, forMode: .common)
            画面循环 = link
            上一帧 = nil
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let size = bounds.size
        guard size.width > 0, size.height > 0, let metal = layer as? CAMetalLayer else { return }
        let scale = window?.backingScaleFactor ?? 2
        metal.contentsScale = scale
        let width = UInt32(max(1, (size.width * scale).rounded()))
        let height = UInt32(max(1, (size.height * scale).rounded()))
        metal.drawableSize = CGSize(width: CGFloat(width), height: CGFloat(height))

        if handle == nil {
            创建(width, height, scale)
        } else if (width, height) != 画面像素 {
            画面像素 = (width, height)
            调整画面(scale)
        }
    }

    private func 创建(_ width: UInt32, _ height: UInt32, _ scale: Double) {
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        handle = 项目目录.withCString { siglus_ios_create(pointer, width, height, scale, $0) }
        guard let handle else {
            控制?.出错(String(localized: "无法运行此视觉小说。"))
            return
        }
        画面像素 = (width, height)
        var logicalWidth: UInt32 = 1280
        var logicalHeight: UInt32 = 720
        siglus_ios_logical_size(handle, &logicalWidth, &logicalHeight)
        逻辑尺寸 = CGSize(width: Double(max(1, logicalWidth)), height: Double(max(1, logicalHeight)))
        调整画面(scale)
        siglus_ios_set_native_messagebox_callback(handle, { userData, requestID, kind, title, message in
            guard let userData else { return }
            let title = title.map { String(cString: $0) } ?? ""
            let message = message.map { String(cString: $0) } ?? ""
            nonisolated(unsafe) let pointer = userData
            Task { @MainActor in
                let view = Unmanaged<MacSiglus画面视图>.fromOpaque(pointer).takeUnretainedValue()
                view.控制?.对话框 = .init(id: requestID, 类型: kind, 标题: title, 内容: message)
            }
        }, pointer)
    }

    /// 按比例放进视图，四周留黑边
    private func 调整画面(_ scale: Double) {
        guard let handle else { return }
        let (width, height) = 画面像素
        let fit = min(Double(width) / 逻辑尺寸.width, Double(height) / 逻辑尺寸.height)
        let viewportWidth = UInt32(max(1, min(Double(width), (逻辑尺寸.width * fit).rounded())))
        let viewportHeight = UInt32(max(1, min(Double(height), (逻辑尺寸.height * fit).rounded())))
        let x = (width - viewportWidth) / 2
        let y = (height - viewportHeight) / 2
        siglus_ios_resize_viewport(handle, width, height, x, y, viewportWidth, viewportHeight)
        画面范围 = CGRect(
            x: Double(x) / scale, y: Double(y) / scale,
            width: Double(viewportWidth) / scale, height: Double(viewportHeight) / scale
        )
    }

    @objc private func 下一帧(_ link: CADisplayLink) {
        guard let handle, !暂停 else { return }
        let elapsed = 上一帧.map { link.timestamp - $0 } ?? link.duration
        上一帧 = link.timestamp
        let milliseconds = UInt32((min(max(elapsed, 0), 0.2) * 1000).rounded())
        switch siglus_ios_step(handle, milliseconds) {
        case 0:
            break
        case 1:
            画面循环?.invalidate()
            画面循环 = nil
            控制?.结束()
        default:
            画面循环?.invalidate()
            画面循环 = nil
            控制?.出错(String(localized: "此视觉小说意外退出。"))
        }
    }

    func 按下(_ code: Int32) {
        guard let handle else { return }
        siglus_ios_key_down(handle, code)
    }

    func 松开(_ code: Int32) {
        guard let handle else { return }
        siglus_ios_key_up(handle, code)
    }

    func 回答(_ id: UInt64, _ value: Int64) {
        guard let handle else { return }
        siglus_ios_submit_messagebox_result(handle, id, value)
    }

    func 销毁() {
        画面循环?.invalidate()
        画面循环 = nil
        guard let handle else { return }
        siglus_ios_set_native_messagebox_callback(handle, nil, nil)
        siglus_ios_destroy(handle)
        self.handle = nil
    }

    // MARK: 鼠标和键盘

    private func 逻辑坐标(_ point: CGPoint) -> CGPoint? {
        guard 画面范围.width > 0, 画面范围.height > 0 else { return nil }
        return CGPoint(
            x: (point.x - 画面范围.minX) * 逻辑尺寸.width / 画面范围.width,
            y: (point.y - 画面范围.minY) * 逻辑尺寸.height / 画面范围.height
        )
    }

    override func 鼠标移动(_ point: CGPoint) {
        guard let handle, let point = 逻辑坐标(point) else { return }
        papervn_siglus_mouse_move(handle, point.x, point.y)
    }

    override func 鼠标按键(_ button: Int, 按下: Bool, _ point: CGPoint) {
        guard let handle, let point = 逻辑坐标(point) else { return }
        // 点按画面时结束快进（按住 Ctrl 时游戏不响应选项）
        if 按下, button == 0, 控制?.快进 == true { 控制?.快进 = false }
        papervn_siglus_mouse_move(handle, point.x, point.y)
        papervn_siglus_mouse_button(handle, Int32(button), 按下 ? 1 : 0)
    }

    override func 滚轮(_ 格数: Int) {
        guard let handle else { return }
        papervn_siglus_mouse_wheel(handle, Int32(格数 * 120))
    }

    override func 按键(_ key: Mac游戏按键, 按下: Bool) {
        guard let code = key.虚拟键码 else { return }
        if 按下 { self.按下(code) } else { 松开(code) }
    }
}
#endif
