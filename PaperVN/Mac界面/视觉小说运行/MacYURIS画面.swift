#if canImport(KiriKiri)
import SwiftUI
import WebKit

/// YU-RIS 的 MIDI 和 Flash（Mac）。Flash 的位置和内容是可观察的状态，由 MacYURIS画面 用 SwiftUI 的 WebView 显示。
@MainActor
@Observable
final class MacYURIS媒体: YURIS界面媒体接口 {
    struct Flash内容: Equatable {
        let id = UUID()
        let 影片: URL
        let 区域: CGRect
        let 画面: CGSize
    }

    private(set) var flash: Flash内容?
    @ObservationIgnored private var MIDI: MIDI播放器?
    @ObservationIgnored private(set) var 元数据回调: ((Int, Double) -> Void)?
    @ObservationIgnored weak var 网页: WebPage?

    nonisolated init() {}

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
        let script = paused ? "pause()" : "resume()"
        Task { _ = try? await 网页?.callJavaScript(script) }
    }

    func 打开Flash(_ file: URL, 区域 area: CGRect, 画面 screen: CGSize, 元数据: @escaping (Int, Double) -> Void) {
        关闭Flash()
        guard 视觉小说运行资源.已安装(.flash) else { return }
        元数据回调 = 元数据
        flash = Flash内容(影片: file, 区域: area, 画面: screen)
    }

    func 关闭Flash() {
        flash = nil
        元数据回调 = nil
        网页 = nil
    }

    func 全部关闭() {
        停止MIDI()
        关闭Flash()
    }
}

/// YU-RIS 的画面：虚拟机在自己的线程上合成，这里按显示器刷新取最新一帧。
struct MacYURIS画面: View {
    let 控制: YURIS运行控制
    let 媒体: MacYURIS媒体
    @State private var 画面: CGImage?
    @State private var 画面尺寸 = CGSize(width: 1, height: 1)
    @State private var 已显示序号 = -1
    @State private var 视图尺寸 = CGSize.zero

    var body: some View {
        TimelineView(.animation) { context in
            ZStack {
                Color.black
                if let 画面 {
                    Image(decorative: 画面, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                }
            }
            .onChange(of: context.date) { _, _ in 取帧() }
        }
        .overlay { 输入层 }
        .overlay(alignment: .topLeading) { flash层 }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { 视图尺寸 = $0 }
        .onAppear { 控制.打开() }
        .onDisappear { 控制.关闭() }
    }

    private func 取帧() {
        guard let (image, sequence, size) = 控制.运行器?.取最新帧(), sequence != 已显示序号 else { return }
        已显示序号 = sequence
        画面尺寸 = size
        画面 = image
    }

    private var 输入层: some View {
        Mac游戏输入层(
            移动: { 发送位置($0) },
            鼠标: { button, down, point in
                guard let input = 控制.运行器?.输入 else { return }
                // 按住 Ctrl 时游戏不响应选项，点按画面就结束快进
                if down, button == 0, 控制.快进 { 控制.快进 = false }
                发送位置(point)
                switch button {
                case 0: input.按键(YURIS输入状态.左键, 按下: down)
                case 1: input.按键(YURIS输入状态.右键, 按下: down)
                default: break
                }
            },
            按键: { key, down in
                guard let input = 控制.运行器?.输入 else { return }
                switch key {
                case .回车: input.按键(YURIS输入状态.回车, 按下: down)
                case .空格: input.按键(YURIS输入状态.空格, 按下: down)
                case .退出: input.按键(YURIS输入状态.退出键, 按下: down)
                case .控制: 控制.快进 = down
                default: break
                }
            }
        )
    }

    /// 视图坐标换成游戏坐标（画面按比例居中）
    private func 发送位置(_ point: CGPoint) {
        guard let input = 控制.运行器?.输入,
              let converted = Mac游戏画面视图.换算(point, 视图: 视图尺寸, 画面: 画面尺寸) else { return }
        input.移动鼠标(x: Int(converted.x), y: Int(converted.y))
    }

    /// Flash 按手册显示在所有图层最前面，放在脚本指定的区域
    @ViewBuilder
    private var flash层: some View {
        if let flash = 媒体.flash, flash.画面.width > 0, flash.画面.height > 0 {
            let scale = min(视图尺寸.width / flash.画面.width, 视图尺寸.height / flash.画面.height)
            let x = (视图尺寸.width - flash.画面.width * scale) / 2
            let y = (视图尺寸.height - flash.画面.height * scale) / 2
            MacYURISFlash视图(内容: flash, 媒体: 媒体) {
                // 点按 Flash：既交给 swf，也告诉游戏（脚本常靠点按跳过）
                控制.运行器?.输入.点按(YURIS输入状态.左键)
            }
            .frame(width: flash.区域.width * scale, height: flash.区域.height * scale)
            .offset(x: x + flash.区域.minX * scale, y: y + flash.区域.minY * scale)
            .id(flash.id)
        }
    }
}

/// 用 Ruffle 播放一个 swf，加载完成后把帧数和帧率告诉虚拟机
private struct MacYURISFlash视图: View {
    let 内容: MacYURIS媒体.Flash内容
    let 媒体: MacYURIS媒体
    let 点按: () -> Void
    @State private var page: WebPage?

    var body: some View {
        Group {
            if let page {
                WebView(page)
                    .webViewContentBackground(.hidden)
                    .webViewTextSelection(.disabled)
                    .webViewMagnificationGestures(.disabled)
            } else {
                Color.black
            }
        }
        .simultaneousGesture(TapGesture().onEnded { 点按() })
        .task(id: 内容.id) {
            var configuration = WebPage.Configuration()
            configuration.websiteDataStore = .nonPersistent()
            configuration.urlSchemeHandlers[URLScheme("papervn-flash")!] = MacYURISFlash资源(影片: 内容.影片)
            // 先放进局部常量再弱引用（直接写 [weak 媒体] 会和外层隐式的强引用冲突）
            let 媒体对象 = 媒体
            let 消息 = MacYURISFlash消息 { [weak 媒体对象] frames, rate in 媒体对象?.元数据回调?(frames, rate) }
            configuration.userContentController.add(消息, name: "flash")
            let page = WebPage(configuration: configuration)
            #if DEBUG
            page.isInspectable = true
            #endif
            self.page = page
            媒体.网页 = page
            do {
                for try await _ in page.load(URLRequest(url: URL(string: "papervn-flash://game/index.html")!)) {}
            } catch {}
        }
    }
}

/// 只提供 Ruffle 和这一个 swf（页面与 iOS 共用，见 YURISFlash页面）
private struct MacYURISFlash资源: URLSchemeHandler {
    let 影片: URL

    func reply(for request: URLRequest) -> AsyncThrowingStream<URLSchemeTaskResult, any Error> {
        let movie = 影片
        return AsyncThrowingStream { continuation in
            guard let url = request.url else {
                continuation.finish(throwing: URLError(.badURL))
                return
            }
            let task = Task.detached(priority: .userInitiated) {
                if let (data, type) = YURISFlash页面.读取(url.path, 影片: movie) {
                    continuation.yield(.response(HTTPURLResponse(
                        url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                        headerFields: ["Content-Type": type, "Content-Length": String(data.count)]
                    )!))
                    continuation.yield(.data(data))
                } else {
                    continuation.yield(.response(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// 页面里的 window.webkit.messageHandlers.flash：帧数与帧率，以及调试日志
private final class MacYURISFlash消息: NSObject, WKScriptMessageHandler {
    let 回调: @MainActor (Int, Double) -> Void

    init(_ 回调: @escaping @MainActor (Int, Double) -> Void) {
        self.回调 = 回调
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let info = message.body as? [String: Any] else { return }
        if let text = info["log"] as? String {
            #if DEBUG
            print("[Flash] \(text)")
            #endif
            return
        }
        guard let frames = info["frames"] as? Int else { return }
        let rate = (info["rate"] as? Double) ?? Double(info["rate"] as? Int ?? 0)
        MainActor.assumeIsolated { 回调(frames, rate) }
    }
}
#endif
