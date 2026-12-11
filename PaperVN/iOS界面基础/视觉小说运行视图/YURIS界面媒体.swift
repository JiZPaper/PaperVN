#if canImport(KiriKiri)
#if canImport(KiriKiri)
import KiriKiri
#endif
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import WebKit

/// 主线程上的 MIDI 播放器和 Flash 视图
@MainActor
final class YURIS界面媒体: NSObject, YURIS界面媒体接口 {
    /// 游戏画面视图。Flash 按手册显示在所有图层最前面
    weak var 容器: UIView? {
        didSet { 布局() }
    }
    /// 轻点 Flash：既交给 swf，也告诉游戏（脚本常靠点按跳过）
    var 轻点回调: ((CGPoint) -> Void)?
    private var MIDI: MIDI播放器?
    private var 网页: WKWebView?
    private var 区域 = CGRect.zero
    private var 画面 = CGSize.zero
    private var 元数据回调: ((Int, Double) -> Void)?

    func 播放MIDI(_ data: Data) {
        MIDI?.停止()
        MIDI = MIDI播放器(数据: data, 循环: false)
        MIDI?.播放()
    }

    func 停止MIDI() {
        MIDI?.停止()
        MIDI = nil
    }

    func 暂停媒体(_ paused: Bool) {
        if paused { MIDI?.暂停() } else { MIDI?.播放() }
        网页?.evaluateJavaScript(paused ? "pause()" : "resume()")
    }

    func 打开Flash(_ file: URL, 区域 area: CGRect, 画面 screen: CGSize, 元数据: @escaping (Int, Double) -> Void) {
        关闭Flash()
        guard 视觉小说运行资源.已安装(.flash) else { return }
        区域 = area
        画面 = screen
        元数据回调 = 元数据
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.setURLSchemeHandler(YURISFlash资源(影片: file), forURLScheme: "papervn-flash")
        configuration.userContentController.add(YURISFlash消息(self), name: "flash")
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        let tap = UITapGestureRecognizer(target: self, action: #selector(轻点(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        web.addGestureRecognizer(tap)
        #if DEBUG
        if #available(iOS 16.4, *) { web.isInspectable = true }
        #endif
        容器?.addSubview(web)
        网页 = web
        布局()
        web.load(URLRequest(url: URL(string: "papervn-flash://game/index.html")!))
    }

    func 关闭Flash() {
        网页?.configuration.userContentController.removeScriptMessageHandler(forName: "flash")
        网页?.removeFromSuperview()
        网页 = nil
        元数据回调 = nil
    }

    fileprivate func 收到消息(_ body: Any) {
        guard let info = body as? [String: Any] else { return }
        if let text = info["log"] as? String {
            #if DEBUG
            print("[Flash] \(text)")
            #endif
            return
        }
        guard let frames = info["frames"] as? Int else { return }
        #if DEBUG
        print("[Flash] 帧数 \(frames) 帧率 \(info["rate"] ?? "")")
        #endif
        元数据回调?(frames, (info["rate"] as? Double) ?? Double(info["rate"] as? Int ?? 0))
    }

    /// 画面在容器里按比例居中，和点按换算用同一套算法
    func 布局() {
        guard let web = 网页, let container = 容器, 画面.width > 0, 画面.height > 0 else { return }
        let bounds = container.bounds
        let scale = min(bounds.width / 画面.width, bounds.height / 画面.height)
        let x = (bounds.width - 画面.width * scale) / 2
        let y = (bounds.height - 画面.height * scale) / 2
        web.frame = CGRect(x: x + 区域.minX * scale, y: y + 区域.minY * scale,
                           width: 区域.width * scale, height: 区域.height * scale)
    }

    @objc private func 轻点(_ gesture: UITapGestureRecognizer) {
        guard let container = 容器 else { return }
        轻点回调?(gesture.location(in: container))
    }

    func 全部关闭() {
        停止MIDI()
        关闭Flash()
    }
}

extension YURIS界面媒体: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
}

/// 消息处理器会被 WebKit 强引用，所以中间隔一层
private final class YURISFlash消息: NSObject, WKScriptMessageHandler {
    weak var 目标: YURIS界面媒体?
    init(_ target: YURIS界面媒体) { 目标 = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        目标?.收到消息(message.body)
    }
}

/// 只提供 Ruffle 和这一个 swf
private final class YURISFlash资源: NSObject, WKURLSchemeHandler {
    private let 影片: URL

    init(影片: URL) {
        self.影片 = 影片
    }


    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        guard let (data, type) = YURISFlash页面.读取(url.path, 影片: 影片) else {
            task.didReceive(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            task.didFinish()
            return
        }
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                        headerFields: ["Content-Type": type, "Content-Length": String(data.count)])!)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
#endif
