#if canImport(KiriKiri)
import AVFoundation
#if canImport(KiriKiri)
import KiriKiri
#endif
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

struct YURIS游戏视图: UIViewRepresentable {
    let 控制: YURIS运行控制

    func makeUIView(context: Context) -> YURIS画面视图 { YURIS画面视图(控制: 控制) }
    func updateUIView(_ uiView: YURIS画面视图, context: Context) {}
    static func dismantleUIView(_ uiView: YURIS画面视图, coordinator: ()) { uiView.停止() }
}

final class YURIS画面视图: UIView {
    private let 控制: YURIS运行控制
    private var 画面循环: CADisplayLink?
    private var 已显示序号 = -1
    private var 画面尺寸 = CGSize.zero

    init(控制: YURIS运行控制) {
        self.控制 = 控制
        super.init(frame: .zero)
        backgroundColor = .black
        layer.contentsGravity = .resizeAspect
        isMultipleTouchEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    /// iOS 的 Flash 显示在这个视图上
    private var 界面媒体: YURIS界面媒体? { 控制.媒体 as? YURIS界面媒体 }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, 画面循环 == nil else { return }
        控制.打开()
        界面媒体?.容器 = self
        界面媒体?.轻点回调 = { [weak self] point in self?.轻点Flash(point) }
        let link = CADisplayLink(target: self, selector: #selector(下一帧))
        link.add(to: .main, forMode: .common)
        画面循环 = link
    }

    func 停止() {
        画面循环?.invalidate()
        画面循环 = nil
        控制.关闭()
    }

    @objc private func 下一帧() {
        guard let (image, sequence, size) = 控制.运行器?.取最新帧(), sequence != 已显示序号 else { return }
        已显示序号 = sequence
        画面尺寸 = size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        界面媒体?.布局()
    }

    private func 轻点Flash(_ point: CGPoint) {
        发送位置(point)
        控制.运行器?.输入.点按(YURIS输入状态.左键)
    }

    private func 发送位置(_ touch: UITouch) {
        发送位置(touch.location(in: self))
    }

    /// 视图坐标换成游戏坐标（画面按比例居中）
    private func 发送位置(_ point: CGPoint) {
        guard let input = 控制.运行器?.输入, 画面尺寸.width > 0, bounds.width > 0, bounds.height > 0 else { return }
        let scale = min(bounds.width / 画面尺寸.width, bounds.height / 画面尺寸.height)
        let origin = CGPoint(x: (bounds.width - 画面尺寸.width * scale) / 2, y: (bounds.height - 画面尺寸.height * scale) / 2)
        input.移动鼠标(x: Int((point.x - origin.x) / scale), y: Int((point.y - origin.y) / scale))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        // 按住 Ctrl 时游戏不响应选项，轻点屏幕就结束快进
        if 控制.快进 { 控制.快进 = false }
        发送位置(touch)
        控制.运行器?.输入.按键(YURIS输入状态.左键, 按下: true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { 发送位置(touch) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { 发送位置(touch) }
        控制.运行器?.输入.按键(YURIS输入状态.左键, 按下: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        控制.运行器?.输入.按键(YURIS输入状态.左键, 按下: false)
    }
}
#endif
