import SwiftUI
import WebKit

/// 网页引擎（TyranoScript、RPG Maker MV/MZ、Ren'Py 网页版和电脑版、其他 HTML5 游戏）。
/// 游戏文件由 `网页游戏资源` 通过自定义 scheme 提供，和 iOS 相同。
struct Mac网页游戏画面: View {
    let 资源: 网页游戏资源
    let vnID: String
    @State private var page: WebPage?

    /// 关掉文字选择和回弹，阻止游戏打开新窗口
    private static let 注入脚本 = """
    (function() {
      var style = document.createElement('style');
      style.textContent = 'html,body{-webkit-user-select:none;user-select:none;overscroll-behavior:none;}html{background:#000;}';
      (document.head || document.documentElement).appendChild(style);
      window.open = function() { return null; };
    })();
    """

    var body: some View {
        Group {
            if let page {
                WebView(page)
                    .webViewMagnificationGestures(.disabled)
                    .webViewLinkPreviews(.disabled)
                    .webViewBackForwardNavigationGestures(.disabled)
                    .webViewTextSelection(.disabled)
                    .webViewContentBackground(.hidden)
            } else {
                Color.black
            }
        }
        .background(Color.black)
        .task(id: vnID) {
            var configuration = WebPage.Configuration()
            configuration.urlSchemeHandlers[URLScheme(网页游戏资源.scheme)!] = Mac网页游戏Scheme处理(资源: 资源)
            configuration.userContentController.addUserScript(WKUserScript(
                source: Self.注入脚本, injectionTime: .atDocumentEnd, forMainFrameOnly: true
            ))
            let page = WebPage(configuration: configuration)
            #if DEBUG
            page.isInspectable = true
            #endif
            self.page = page
            let url = 网页游戏资源.入口URL(作品: vnID, 入口: 资源.入口)
            do {
                for try await _ in page.load(URLRequest(url: url)) {}
            } catch {
                // 加载失败时页面本身会显示错误
            }
        }
    }
}

private struct Mac网页游戏Scheme处理: URLSchemeHandler {
    let 资源: 网页游戏资源

    func reply(for request: URLRequest) -> AsyncThrowingStream<URLSchemeTaskResult, any Error> {
        let resource = 资源
        return AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                let (response, data) = resource.回应(request)
                continuation.yield(.response(response))
                if !data.isEmpty { continuation.yield(.data(data)) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
