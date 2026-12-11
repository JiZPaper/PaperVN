import AVFoundation
import AppKit
import SwiftUI

/// NScripter 的画面（与 iOS 同一套绘制：坐标按游戏的逻辑分辨率乘以缩放，文字按实际大小排版）。
/// 输入：左键点按，右键或 Esc 相当于 NScripter 的右键，回车或空格翻页，按住 Control 快进。
struct MacNScripter画面: View {
    let 解释器: NScripter解释器
    @State private var 按下位置: CGPoint?

    var body: some View {
        GeometryReader { proxy in
            let width = CGFloat(解释器.屏幕宽)
            let height = CGFloat(解释器.屏幕高)
            let scale = min(proxy.size.width / width, proxy.size.height / height)
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    MacNScripter场景层(解释器: 解释器, 场景: 解释器.显示场景, 缩放: scale)
                        .id(解释器.场景版本)
                        .zIndex(Double(解释器.场景版本))
                        .transition(.asymmetric(insertion: 过渡(解释器.过渡类型), removal: .identity))
                }
                .modifier(MacNScripter色调(单色: 解释器.显示场景.单色, 反色: 解释器.显示场景.反色))

                输入层(scale)

                按钮按下层(scale)

                // 选项按钮要能点按，所以文字框放在输入层上面（只有选择时接收点按）
                if 解释器.文本框可见 {
                    MacNScripter文本框层(解释器: 解释器, 缩放: scale)
                        .transition(.opacity)
                }
            }
            .frame(width: width * scale, height: height * scale, alignment: .topLeading)
            .offset(x: 解释器.震动偏移.width * scale, y: 解释器.震动偏移.height * scale)
            .clipped()
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            .animation(.easeOut(duration: 0.2), value: 解释器.文本框可见)
        }
        .background(Color.black)
        .overlay {
            if let player = 解释器.内置影片 {
                Mac内置影片(影片: player) { 解释器.影片结束() }
                    .id(ObjectIdentifier(player))
            } else if let url = 解释器.影片 {
                Mac系统影片(地址: url) { 解释器.影片结束() }
                    .id(url)
            }
        }
    }

    private func 输入层(_ scale: CGFloat) -> some View {
        Mac游戏输入层(
            移动: { point in
                if 按下位置 != nil { 按下位置 = CGPoint(x: point.x / scale, y: point.y / scale) }
            },
            鼠标: { button, down, point in
                let location = CGPoint(x: point.x / scale, y: point.y / scale)
                switch (button, down) {
                case (0, true):
                    if 解释器.快进 { 解释器.快进 = false }
                    按下位置 = location
                case (0, false):
                    按下位置 = nil
                    解释器.轻点(location)
                case (1, false):
                    解释器.取消()
                default:
                    break
                }
            },
            按键: { key, down in
                switch (key, down) {
                case (.回车, true), (.空格, true):
                    解释器.轻点(nil)
                case (.退出, true):
                    解释器.取消()
                case (.控制, _):
                    解释器.快进 = down
                    if down { 解释器.自动 = false; 解释器.轻点(nil) }
                default:
                    break
                }
            }
        )
    }

    /// NScripter 的效果编号：2～9 百叶窗与帷幕（这里都按方向揭开），11～14 卷动，其余淡入淡出。
    private func 过渡(_ type: Int) -> AnyTransition {
        switch type {
        case 1: .identity
        case 2, 6: .modifier(active: MacNScripter揭开(进度: 0, 方向: .leading), identity: MacNScripter揭开(进度: 1, 方向: .leading))
        case 3, 7: .modifier(active: MacNScripter揭开(进度: 0, 方向: .trailing), identity: MacNScripter揭开(进度: 1, 方向: .trailing))
        case 4, 8: .modifier(active: MacNScripter揭开(进度: 0, 方向: .top), identity: MacNScripter揭开(进度: 1, 方向: .top))
        case 5, 9: .modifier(active: MacNScripter揭开(进度: 0, 方向: .bottom), identity: MacNScripter揭开(进度: 1, 方向: .bottom))
        case 11: .move(edge: .trailing)
        case 12: .move(edge: .leading)
        case 13: .move(edge: .bottom)
        case 14: .move(edge: .top)
        default: .opacity
        }
    }

    @ViewBuilder
    private func 按钮按下层(_ scale: CGFloat) -> some View {
        if 解释器.等待 == .按钮, let point = 按下位置,
           let button = 解释器.按钮.first(where: { $0.区域.contains(point) }) {
            Group {
                if let rect = button.按下图像, let tag = 解释器.按钮图像,
                   let source = 解释器.图像(tag)?.格.first, let cropped = source.cropping(to: rect) {
                    Image(decorative: cropped, scale: 1)
                        .resizable()
                        .frame(width: button.区域.width * scale, height: button.区域.height * scale)
                } else if let number = button.精灵, let sprite = 解释器.显示场景.精灵[number],
                          let image = 解释器.图像(sprite.标签), image.格.count > 1 {
                    Image(decorative: image.格[1], scale: 1)
                        .resizable()
                        .frame(width: CGFloat(image.宽) * scale, height: CGFloat(image.高) * scale)
                } else {
                    Rectangle().fill(.white.opacity(0.15))
                        .frame(width: button.区域.width * scale, height: button.区域.height * scale)
                }
            }
            .offset(x: button.区域.minX * scale, y: button.区域.minY * scale)
            .allowsHitTesting(false)
        }
    }
}

private struct MacNScripter揭开: ViewModifier {
    let 进度: CGFloat
    let 方向: Edge

    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { proxy in
                let size = proxy.size
                switch 方向 {
                case .leading:
                    Rectangle().frame(width: size.width * 进度).frame(maxWidth: .infinity, alignment: .leading)
                case .trailing:
                    Rectangle().frame(width: size.width * 进度).frame(maxWidth: .infinity, alignment: .trailing)
                case .top:
                    Rectangle().frame(height: size.height * 进度).frame(maxHeight: .infinity, alignment: .top)
                case .bottom:
                    Rectangle().frame(height: size.height * 进度).frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
    }
}

private struct MacNScripter色调: ViewModifier {
    let 单色: UInt32?
    let 反色: Bool

    func body(content: Content) -> some View {
        let tinted = content
            .grayscale(单色 == nil ? 0 : 1)
            .colorMultiply(单色.map { Color(nscripter: $0) } ?? .white)
        if 反色 { tinted.colorInvert() } else { tinted }
    }
}

private struct MacNScripter场景层: View {
    let 解释器: NScripter解释器
    let 场景: NScripter场景
    let 缩放: CGFloat

    var body: some View {
        let layers = 分层
        ZStack(alignment: .topLeading) {
            if let color = 场景.背景颜色 {
                Color(nscripter: color)
            }
            if let tag = 场景.背景图像 {
                Color.black
                精灵视图(NScripter精灵(标签: tag, x: 0, y: 0))
            }
            ForEach(layers.下层, id: \.0) { 精灵视图($0.1) }
            ForEach(["l", "c", "r"], id: \.self) { position in
                if let sprite = 场景.立绘[position] { 精灵视图(sprite) }
            }
            ForEach(layers.上层, id: \.0) { 精灵视图($0.1) }
        }
        .frame(
            width: CGFloat(解释器.屏幕宽) * 缩放,
            height: CGFloat(解释器.屏幕高) * 缩放,
            alignment: .topLeading
        )
    }

    private var 分层: (下层: [(Int, NScripter精灵)], 上层: [(Int, NScripter精灵)]) {
        let sorted = 场景.精灵.sorted { $0.key > $1.key }
        let threshold = 499
        return (sorted.filter { $0.key >= threshold }.map { ($0.key, $0.value) },
                sorted.filter { $0.key < threshold }.map { ($0.key, $0.value) })
    }

    @ViewBuilder
    private func 精灵视图(_ sprite: NScripter精灵) -> some View {
        if sprite.可见, let image = 解释器.图像(sprite.标签) {
            let frame = image.格[min(max(0, sprite.格), image.格.count - 1)]
            Image(decorative: frame, scale: 1)
                .resizable()
                .interpolation(.high)
                .frame(width: CGFloat(frame.width) * 缩放, height: CGFloat(frame.height) * 缩放)
                .opacity(Double(sprite.透明度) / 255)
                .offset(x: CGFloat(sprite.x) * 缩放, y: CGFloat(sprite.y) * 缩放)
        }
    }
}

private struct MacNScripter文本框层: View {
    let 解释器: NScripter解释器
    let 缩放: CGFloat
    @State private var 闪烁 = false

    var body: some View {
        let box = 解释器.文本框
        let pitch = CGFloat(box.字高 + box.行距) * 缩放
        ZStack(alignment: .topLeading) {
            窗口(box)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(解释器.页面.enumerated()), id: \.offset) { _, line in
                    行文字(line, box)
                        .frame(height: pitch, alignment: .topLeading)
                }
                if case .选择(let options) = 解释器.等待 {
                    ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                        Button {
                            解释器.选择(index)
                        } label: {
                            Text(verbatim: option)
                                .font(字体(box))
                                .tracking(CGFloat(box.字距) * 缩放)
                                .fixedSize()
                                .frame(height: pitch, alignment: .topLeading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(MacNScripter选项样式(
                            选中: Color(nscripter: 解释器.选择颜色.选中),
                            未选中: Color(nscripter: 解释器.选择颜色.未选中)
                        ))
                    }
                }
            }
            .shadow(color: box.阴影 ? .black.opacity(0.9) : .clear, radius: 0, x: 缩放, y: 缩放)
            .offset(x: CGFloat(box.文字x) * 缩放, y: CGFloat(box.文字y) * 缩放)

            if case .点击(let page) = 解释器.等待 {
                Image(systemName: page ? "arrowtriangle.down.fill" : "arrowtriangle.right.fill")
                    .font(.system(size: CGFloat(box.字宽) * 0.5 * 缩放))
                    .foregroundStyle(.white)
                    .opacity(闪烁 ? 0.25 : 1)
                    .animation(.easeInOut(duration: 0.6).repeatForever(), value: 闪烁)
                    .onAppear { 闪烁 = true }
                    .onDisappear { 闪烁 = false }
                    .offset(
                        x: CGFloat(box.窗口x2 - box.字宽) * 缩放,
                        y: CGFloat(box.窗口y2 - box.字高) * 缩放
                    )
                    .accessibilityHidden(true)
            }
        }
        .allowsHitTesting(是选择)
    }

    private var 是选择: Bool {
        if case .选择 = 解释器.等待 { return true }
        return false
    }

    @ViewBuilder
    private func 窗口(_ box: NScripter文本框) -> some View {
        let rect = CGRect(
            x: CGFloat(box.窗口x1) * 缩放, y: CGFloat(box.窗口y1) * 缩放,
            width: CGFloat(box.窗口x2 - box.窗口x1 + 1) * 缩放, height: CGFloat(box.窗口y2 - box.窗口y1 + 1) * 缩放
        )
        if let tag = box.窗口图像, let image = 解释器.图像(tag)?.格.first {
            Image(decorative: image, scale: 1)
                .resizable()
                .frame(width: CGFloat(image.width) * 缩放, height: CGFloat(image.height) * 缩放)
                .offset(x: rect.minX, y: rect.minY)
        } else if let color = box.窗口颜色 {
            // 和 NScripter 一样把窗口范围内的画面乘上窗口颜色
            Rectangle()
                .fill(Color(nscripter: color))
                .blendMode(.multiply)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        }
    }

    private func 字体(_ box: NScripter文本框) -> Font {
        let size = CGFloat(box.字宽) * 缩放
        if let name = 解释器.字体名 {
            return .custom(name, fixedSize: size)
        }
        return .system(size: size, weight: box.粗体 ? .medium : .regular)
    }

    /// 一行里各段文字颜色不同：拼成一个 AttributedString
    private func 行文字(_ line: [NScripter文字片段], _ box: NScripter文本框) -> some View {
        var attributed = AttributedString()
        for part in line {
            var piece = AttributedString(part.文字)
            piece.foregroundColor = Color(nscripter: part.颜色)
            attributed += piece
        }
        return Text(attributed)
            .font(字体(box))
            .tracking(CGFloat(box.字距) * 缩放)
            .lineLimit(1)
            .fixedSize()
    }
}

private struct MacNScripter选项样式: ButtonStyle {
    let 选中: Color
    let 未选中: Color
    @State private var 悬停 = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed || 悬停 ? 选中 : 未选中)
            .onHover { 悬停 = $0 }
    }
}

extension Color {
    init(nscripter value: UInt32) {
        self.init(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }
}

// MARK: - 存档与历史记录

struct MacNScripter存档页面: View {
    enum 存档模式 { case 保存, 加载 }

    let 解释器: NScripter解释器
    let 模式: 存档模式
    let 完成: () -> Void
    @State private var 刷新 = 0
    @State private var 替换位置: Int?

    var body: some View {
        NavigationStack {
            List {
                ForEach(1...NScripter解释器.存档数量, id: \.self) { slot in
                    let summary = 解释器.存档摘要(slot)
                    Button {
                        选择(slot, 已有: summary != nil)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(String(format: String(localized: "存档%lld"), slot))
                                    .font(.headline)
                                Spacer()
                                if let summary {
                                    Text(summary.时间, format: .dateTime.year().month().day().hour().minute())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(verbatim: summary?.预览.isEmpty == false ? summary!.预览 : String(localized: "空"))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(模式 == .加载 && summary == nil)
                    .contextMenu {
                        if summary != nil {
                            Button("删除", role: .destructive) {
                                解释器.删除存档(slot)
                                刷新 += 1
                            }
                        }
                    }
                }
            }
            .id(刷新)
            .navigationTitle(模式 == .保存 ? "保存" : "加载")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { 完成() }
                }
            }
            .confirmationDialog(
                "要替换此存档吗？",
                isPresented: Binding(get: { 替换位置 != nil }, set: { if !$0 { 替换位置 = nil } }),
                titleVisibility: .visible
            ) {
                Button("替换", role: .destructive) {
                    if let slot = 替换位置 { 保存(slot) }
                }
            }
        }
        .frame(minWidth: 460, minHeight: 520)
    }

    private func 选择(_ slot: Int, 已有: Bool) {
        switch 模式 {
        case .保存:
            if 已有 { 替换位置 = slot } else { 保存(slot) }
        case .加载:
            解释器.载入(slot)
            完成()
        }
    }

    private func 保存(_ slot: Int) {
        try? 解释器.存储(到: slot)
        完成()
    }
}

struct MacNScripter历史记录页面: View {
    let 解释器: NScripter解释器
    let 完成: () -> Void

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    ForEach(Array(解释器.回想.enumerated()), id: \.offset) { index, page in
                        Text(verbatim: page)
                            .textSelection(.enabled)
                            .id(index)
                    }
                }
                .onAppear { proxy.scrollTo(解释器.回想.count - 1, anchor: .bottom) }
            }
            .overlay {
                if 解释器.回想.isEmpty {
                    ContentUnavailableView("无历史记录", systemImage: "text.alignleft")
                }
            }
            .navigationTitle("历史记录")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { 完成() }
                }
            }
        }
        .frame(minWidth: 460, minHeight: 520)
    }
}

// MARK: - 影片

/// 自己解码的影片（MPEG-1 等）：按显示器刷新取帧，点按跳过。
struct Mac内置影片: View {
    let 影片: 视觉小说影片
    let 结束: () -> Void
    @State private var 画面: CGImage?
    @State private var 已结束 = false
    @Environment(\.controlActiveState) private var 窗口状态

    var body: some View {
        TimelineView(.animation(paused: 已结束)) { context in
            ZStack {
                Color.black
                if let 画面 {
                    Image(decorative: 画面, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                }
            }
            .onChange(of: context.date) { _, _ in 下一帧() }
        }
        .contentShape(Rectangle())
        .onTapGesture { 跳过() }
        .onKeyPress(.escape) { 跳过(); return .handled }
        .onAppear { 影片.开始() }
        .onDisappear { 影片.停止() }
    }

    private func 下一帧() {
        guard !已结束 else { return }
        if let frame = 影片.取帧(),
           let provider = CGDataProvider(data: Data(bytes: frame.像素, count: frame.宽 * frame.高 * 4) as CFData) {
            let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            画面 = CGImage(width: frame.宽, height: frame.高, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: frame.宽 * 4,
                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: info),
                         provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
        if 影片.已结束 { 跳过() }
    }

    private func 跳过() {
        guard !已结束 else { return }
        已结束 = true
        影片.停止()
        结束()
    }
}

/// 系统能直接播放的影片（MP4 等）：点按跳过，放不了的格式马上结束。
struct Mac系统影片: View {
    let 地址: URL
    let 结束: () -> Void
    @State private var 播放器: AVPlayer?
    @State private var 已结束 = false

    var body: some View {
        ZStack {
            Color.black
            if let 播放器 {
                Mac影片图层(播放器: 播放器)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { 跳过() }
        .onKeyPress(.escape) { 跳过(); return .handled }
        .task {
            let item = AVPlayerItem(url: 地址)
            let player = AVPlayer(playerItem: item)
            播放器 = player
            player.play()
            // 播完、播放失败或无法打开时结束
            while !Task.isCancelled {
                if item.status == .failed || item.error != nil { break }
                if item.status == .readyToPlay, item.duration.isNumeric,
                   item.currentTime() >= item.duration { break }
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard !Task.isCancelled else { return }
            跳过()
        }
        .onDisappear { 播放器?.pause() }
    }

    private func 跳过() {
        guard !已结束 else { return }
        已结束 = true
        播放器?.pause()
        结束()
    }
}

/// 只显示画面的 AVPlayerLayer（SwiftUI 的 VideoPlayer 会带播放控制）
private struct Mac影片图层: NSViewRepresentable {
    let 播放器: AVPlayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVPlayerLayer(player: 播放器)
        layer.videoGravity = .resizeAspect
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = 播放器
    }
}
