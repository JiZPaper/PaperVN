#if canImport(Siglus) && canImport(UIKit)
import Siglus
import SwiftUI
import UIKit

struct 帧缓冲游戏视图: UIViewRepresentable {
    let 控制: 帧缓冲游戏控制

    func makeUIView(context: Context) -> 帧缓冲画面视图 { 帧缓冲画面视图(控制: 控制) }
    func updateUIView(_ uiView: 帧缓冲画面视图, context: Context) {}
    static func dismantleUIView(_ uiView: 帧缓冲画面视图, coordinator: ()) { uiView.停止() }
}

final class 帧缓冲画面视图: UIView {
    private let 控制: 帧缓冲游戏控制
    private var 画面循环: CADisplayLink?
    private var 上一帧: CFTimeInterval?
    private var 画面尺寸 = CGSize.zero

    init(控制: 帧缓冲游戏控制) {
        self.控制 = 控制
        super.init(frame: .zero)
        backgroundColor = .black
        layer.contentsGravity = .resizeAspect
        isMultipleTouchEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, 画面循环 == nil else { return }
        控制.打开()
        let link = CADisplayLink(target: self, selector: #selector(下一帧))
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
        layer.contents = image
        CATransaction.commit()
    }

    /// 视图坐标换成游戏画面的像素坐标（画面按比例居中）
    private func 发送位置(_ touch: UITouch) {
        guard let handle = 控制.handle, 画面尺寸.width > 0, bounds.width > 0, bounds.height > 0 else { return }
        let scale = min(bounds.width / 画面尺寸.width, bounds.height / 画面尺寸.height)
        let origin = CGPoint(x: (bounds.width - 画面尺寸.width * scale) / 2, y: (bounds.height - 画面尺寸.height * scale) / 2)
        let point = touch.location(in: self)
        game_fb_pointer_move(handle, Int32((point.x - origin.x) / scale), Int32((point.y - origin.y) / scale))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let handle = 控制.handle else { return }
        发送位置(touch)
        game_fb_pointer_button(handle, 0, 1)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { 发送位置(touch) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let handle = 控制.handle else { return }
        发送位置(touch)
        game_fb_pointer_button(handle, 0, 0)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let handle = 控制.handle else { return }
        game_fb_pointer_button(handle, 0, 0)
    }
}
#endif
