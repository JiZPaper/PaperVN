import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 截屏大图（详情页上的弹窗）：弹窗比例跟随图片；← → 切换，可以把原图保存到文件。
/// 内容安全规则与缩略图相同（受限的截屏模糊或隐藏，连续点按两次显示；露骨的只有在网站上开启敏感内容后才能显示）。
struct Mac截屏查看器: View {
    let 截屏们: [视觉小说截图]
    let 当前截屏: 视觉小说截图

    init(截屏们: [视觉小说截图], 当前: 视觉小说截图) {
        self.截屏们 = 截屏们
        当前截屏 = 当前
        _序号 = State(initialValue: 截屏们.firstIndex(of: 当前) ?? 0)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var 序号: Int
    @State private var 图片尺寸: CGSize?
    @State private var 正在保存 = false
    @State private var 错误: String?
    @Mac内容安全设置读取 private var 安全

    private var 当前: 视觉小说截图? { 截屏们.indices.contains(序号) ? 截屏们[序号] : nil }

    /// 窗口内容的大小：按图片比例，放进屏幕可见区域的八成
    private var 内容尺寸: CGSize {
        let ratio = 图片尺寸.map { $0.width / max($0.height, 1) } ?? 16 / 9
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let maxWidth = min(screen.width * 0.8, 1400)
        let maxHeight = screen.height * 0.8 - 56
        var width = maxWidth
        var height = width / ratio
        if height > maxHeight {
            height = maxHeight
            width = height * ratio
        }
        return CGSize(width: width.rounded(), height: height.rounded())
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let 当前 {
                    Mac安全图片(
                        当前.url ?? 当前.thumbnail,
                        sexual: 当前.sexual,
                        violence: 当前.violence,
                        contentMode: .fit,
                        允许解除: true,
                        按视觉小说截屏规则: true
                    )
                        .id(当前.id)
                }
            }
            .frame(width: 内容尺寸.width, height: 内容尺寸.height)
            .background(.black)
            HStack(spacing: 10) {
                Button { 切换(-1) } label: { Image(systemName: "chevron.left") }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(序号 == 0)
                    .accessibilityLabel("上一张")
                Text(verbatim: "\(序号 + 1)/\(截屏们.count)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button { 切换(1) } label: { Image(systemName: "chevron.right") }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(序号 >= 截屏们.count - 1)
                    .accessibilityLabel("下一张")
                Spacer()
                Button("保存图像…") { 保存() }
                    .keyboardShortcut("s", modifiers: .command)
                    // 受内容安全限制的截屏不能直接保存
                    .disabled(正在保存 || 当前 == nil || 安全.视觉小说截屏需要限制(
                        sexual: 当前?.sexual,
                        violence: 当前?.violence
                    ))
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .task(id: 当前?.id) {
            guard let url = (当前?.url ?? 当前?.thumbnail).flatMap(URL.init(string:)),
                  let image = await Mac图片缓存.shared.图片(url) else { return }
            let rep = image.representations.first
            let size = rep.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? image.size
            withAnimation(.easeInOut(duration: 0.2)) { 图片尺寸 = size }
        }
        .alert("无法保存", isPresented: Binding(get: { 错误 != nil }, set: { if !$0 { 错误 = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(verbatim: 错误 ?? "")
        }
    }

    private func 切换(_ step: Int) {
        let next = 序号 + step
        guard 截屏们.indices.contains(next) else { return }
        序号 = next
    }

    /// 下载原图并用“存储”面板选择位置（文件名沿用 VNDB 的文件名）
    private func 保存() {
        guard let url = (当前?.url ?? 当前?.thumbnail).flatMap(URL.init(string:)) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = url.lastPathComponent
        panel.allowedContentTypes = [UTType(filenameExtension: url.pathExtension) ?? .image]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        正在保存 = true
        Task {
            defer { 正在保存 = false }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                try data.write(to: destination, options: .atomic)
            } catch {
                错误 = error.localizedDescription
            }
        }
    }
}
