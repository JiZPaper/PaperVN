import SwiftUI

/// 打开运行窗口用的参数（WindowGroup 按它区分窗口：同一部作品只开一个窗口）
struct Mac运行参数: Codable, Hashable {
    let vnID: String
    let 标题: String
}

extension Mac运行参数 {
    static let 窗口标识 = "视觉小说运行"
}

/// 运行视觉小说的窗口。Mac 上每部作品单独一个窗口，可以调整大小和全屏；
/// 游戏操作（保存、快进、游戏菜单等）放在窗口工具栏里。流程与 iOS 的运行页面相同。
struct Mac视觉小说运行窗口: View {
    let 参数: Mac运行参数

    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var scenePhase
    @State private var 状态: 运行状态 = .载入中
    @State private var 显示退出确认 = false
    @State private var NScripter界面: NScripter系统请求?
    @State private var 正在访问的文件夹: URL?
    @State private var 兼容问题: [视觉小说兼容问题] = []
    @State private var 显示兼容提示 = false
    @State private var 资源下载 = 视觉小说运行资源下载()
    @State private var 缺少的资源: [视觉小说运行资源包] = []
    @State private var 显示资源提示 = false
    @State private var 资源提示回答: CheckedContinuation<Bool, Never>?
    @State private var 资源下载错误: String?
    @State private var 空间不足说明: String?

    private var vnID: String { 参数.vnID }

    private enum 运行状态 {
        case 载入中
        case 下载资源
        case 网页(网页游戏资源)
        case nscripter(NScripter解释器)
        #if canImport(Siglus)
        case siglus(Siglus运行控制)
        case 帧缓冲(帧缓冲游戏控制)
        #endif
        #if canImport(KiriKiri)
        case yuris(YURIS运行控制, MacYURIS媒体)
        #endif
        case 错误(String)

        /// 有尚未保存的进度：关闭前要确认
        var 正在游戏: Bool {
            switch self {
            case .载入中, .下载资源, .网页, .错误: false
            default: true
            }
        }
    }

    var body: some View {
        内容
            .frame(minWidth: 640, minHeight: 400)
            .background(Color.black)
            .preferredColorScheme(.dark)
            .navigationTitle(参数.标题)
            .toolbar { 工具栏 }
            .task { await 载入() }
            .onDisappear { 结束() }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    视觉小说游玩记录.shared.开始(作品: vnID)
                    暂停(false)
                case .background:
                    视觉小说游玩记录.shared.结束()
                    暂停(true)
                default:
                    break
                }
            }
            .alert("需要下载资源", isPresented: $显示资源提示) {
                Button("下载（\(资源下载大小文本)）") { 回答资源提示(true) }
                Button("取消", role: .cancel) { 回答资源提示(false) }
            } message: {
                Text("运行此视觉小说需要下载\(缺少的资源名称)。")
            }
            .alert("无法下载资源", isPresented: Binding(get: { 资源下载错误 != nil }, set: { _ in })) {
                Button("重试") {
                    资源下载错误 = nil
                    回答资源提示(true)
                }
                Button("取消", role: .cancel) {
                    资源下载错误 = nil
                    回答资源提示(false)
                }
            } message: {
                Text(verbatim: 资源下载错误 ?? "")
            }
            .alert("储存空间不足", isPresented: Binding(get: { 空间不足说明 != nil }, set: { _ in })) {
                Button("好", role: .cancel) {
                    空间不足说明 = nil
                    回答资源提示(false)
                }
            } message: {
                Text(verbatim: 空间不足说明 ?? "")
            }
            .alert("可能与预期效果不符", isPresented: $显示兼容提示) {
                Button("不再显示") {
                    不再提示(兼容问题)
                    开始运行()
                }
                Button("好", role: .cancel) { 开始运行() }
            } message: {
                Text(verbatim: 兼容问题.map(\.说明).joined(separator: "\n"))
            }
            .confirmationDialog("要退出吗？", isPresented: $显示退出确认, titleVisibility: .visible) {
                Button("退出", role: .destructive) { 关闭窗口() }
            } message: {
                Text("尚未保存的进度将会丢失。")
            }
            .sheet(item: $NScripter界面, onDismiss: 系统界面关闭) { request in
                if case .nscripter(let interpreter) = 状态 {
                    switch request {
                    case .存储: MacNScripter存档页面(解释器: interpreter, 模式: .保存) { NScripter界面 = nil }
                    case .载入: MacNScripter存档页面(解释器: interpreter, 模式: .加载) { NScripter界面 = nil }
                    case .回想, .菜单: MacNScripter历史记录页面(解释器: interpreter) { NScripter界面 = nil }
                    }
                }
            }
    }

    // MARK: 画面

    @ViewBuilder
    private var 内容: some View {
        switch 状态 {
        case .载入中:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .下载资源:
            资源下载进度
        case .网页(let resources):
            Mac网页游戏画面(资源: resources, vnID: vnID)
        case .nscripter(let interpreter):
            MacNScripter画面(解释器: interpreter)
                .onChange(of: interpreter.已结束) { _, ended in
                    if ended { 关闭窗口() }
                }
                .onChange(of: interpreter.系统请求) { _, request in
                    guard let request else { return }
                    if request == .菜单 {
                        // 脚本请求右键菜单：保存、加载等都在窗口工具栏里，直接继续
                        interpreter.系统请求完成()
                    } else {
                        NScripter界面 = request
                    }
                }
                .overlay {
                    if let message = interpreter.错误 { 错误提示(message) }
                }
        #if canImport(Siglus)
        case .siglus(let control):
            MacSiglus画面(控制: control)
                .onChange(of: control.已结束) { _, ended in
                    if ended { 关闭窗口() }
                }
                .overlay {
                    if let message = control.错误 { 错误提示(message) }
                }
                .alert(
                    control.对话框?.标题 ?? "",
                    isPresented: Binding(get: { control.对话框 != nil }, set: { if !$0 { control.对话框 = nil } }),
                    presenting: control.对话框
                ) { dialog in
                    switch dialog.类型 {
                    case 1:
                        Button("好") { control.回答(0) }
                        Button("取消", role: .cancel) { control.回答(1) }
                    case 2:
                        Button("是") { control.回答(0) }
                        Button("否", role: .cancel) { control.回答(1) }
                    case 3:
                        Button("是") { control.回答(0) }
                        Button("否") { control.回答(1) }
                        Button("取消", role: .cancel) { control.回答(2) }
                    default:
                        Button("好", role: .cancel) { control.回答(0) }
                    }
                } message: { dialog in
                    Text(verbatim: dialog.内容)
                }
        case .帧缓冲(let control):
            Mac帧缓冲画面(控制: control)
                .onChange(of: control.已结束) { _, ended in
                    if ended { 关闭窗口() }
                }
                .overlay {
                    if let message = control.错误 { 错误提示(message) }
                }
        #endif
        #if canImport(KiriKiri)
        case .yuris(let control, let media):
            MacYURIS画面(控制: control, 媒体: media)
                .onChange(of: control.已结束) { _, ended in
                    if ended { 关闭窗口() }
                }
                .overlay {
                    if let message = control.错误 { 错误提示(message) }
                }
                .alert(
                    control.对话框?.请求.标题 ?? "",
                    isPresented: Binding(get: { control.对话框 != nil }, set: { _ in }),
                    presenting: control.对话框
                ) { dialog in
                    switch dialog.请求.类型 {
                    case 1:
                        Button("是") { control.回答(1) }
                        Button("否", role: .cancel) { control.回答(2) }
                    case 2:
                        Button("好") { control.回答(1) }
                        Button("取消", role: .cancel) { control.回答(2) }
                    case 3:
                        Button("是") { control.回答(1) }
                        Button("否") { control.回答(2) }
                        Button("取消", role: .cancel) { control.回答(3) }
                    default:
                        Button("好", role: .cancel) { control.回答(1) }
                    }
                } message: { dialog in
                    Text(verbatim: dialog.请求.内容)
                }
        #endif
        case .错误(let message):
            错误提示(message)
        }
    }

    private var 资源下载进度: some View {
        VStack(spacing: 12) {
            Text(资源下载.当前阶段 == .下载 ? "正在下载资源…" : "正在安装资源…")
            if 资源下载.当前阶段 == .下载 {
                ProgressView(value: 资源下载.进度)
                    .frame(width: 240)
                Text(verbatim: 资源下载.进度.formatted(.percent.precision(.fractionLength(0))))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func 错误提示(_ message: String) -> some View {
        ContentUnavailableView {
            Label("无法运行视觉小说", systemImage: "exclamationmark.triangle")
        } description: {
            Text(verbatim: message)
        } actions: {
            Button("关闭") { 关闭窗口() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    // MARK: 工具栏

    @ToolbarContentBuilder
    private var 工具栏: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            switch 状态 {
            case .nscripter(let interpreter):
                Button("保存", systemImage: "square.and.arrow.down") { NScripter界面 = .存储 }
                    .disabled(!interpreter.可以存档)
                Button("加载", systemImage: "square.and.arrow.up") { NScripter界面 = .载入 }
                Button("历史记录", systemImage: "text.alignleft") { NScripter界面 = .回想 }
                Toggle(isOn: Binding(get: { interpreter.快进 }, set: {
                    interpreter.快进 = $0
                    if $0 { interpreter.自动 = false; interpreter.轻点(nil) }
                })) {
                    Label("快进", systemImage: "forward")
                }
                .help("快进（也可以按住Control键）")
                Toggle(isOn: Binding(get: { interpreter.自动 }, set: {
                    interpreter.自动 = $0
                    if $0 { interpreter.快进 = false }
                })) {
                    Label("自动", systemImage: "play")
                }
            #if canImport(Siglus)
            case .siglus(let control):
                Button("游戏菜单", systemImage: "list.bullet") { control.打开菜单() }
                Toggle(isOn: Binding(get: { control.快进 }, set: { control.快进 = $0 })) {
                    Label("快进", systemImage: "forward")
                }
            case .帧缓冲(let control):
                Button("游戏菜单", systemImage: "list.bullet") { control.打开菜单() }
                Toggle(isOn: Binding(get: { control.快进 }, set: { control.快进 = $0 })) {
                    Label("快进", systemImage: "forward")
                }
            #endif
            #if canImport(KiriKiri)
            case .yuris(let control, _):
                Button("游戏菜单", systemImage: "list.bullet") { control.辅助点按() }
                Toggle(isOn: Binding(get: { control.快进 }, set: { control.快进 = $0 })) {
                    Label("快进", systemImage: "forward")
                }
            #endif
            default:
                EmptyView()
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button("退出", systemImage: "xmark") {
                if 状态.正在游戏 { 显示退出确认 = true } else { 关闭窗口() }
            }
        }
    }

    // MARK: 载入（与 iOS 的运行页面相同）

    private func 载入() async {
        do {
            let center = 视觉小说文件夹中心.shared
            let folder = try center.文件夹地址(作品: vnID)
            if folder.startAccessingSecurityScopedResource() { 正在访问的文件夹 = folder }
            var recognition = center.记录(作品: vnID)?.识别
            if recognition == nil || recognition?.引擎.可运行 == false {
                // 文件夹的内容可能变了（例如刚下载完），再识别一次
                recognition = await center.重新识别(作品: vnID)
            }
            guard let recognition else { throw 视觉小说运行错误.无法识别 }
            let root = recognition.根目录.isEmpty ? folder : folder.appending(path: recognition.根目录, directoryHint: .isDirectory)
            switch recognition.引擎.运行方式 {
            case .网页:
                guard let package = recognition.网页包 else { throw 视觉小说运行错误.无法识别 }
                let resources = try await Task.detached(priority: .userInitiated) {
                    try 网页游戏资源(游戏文件夹: folder, 包: package)
                }.value
                状态 = .网页(resources)
            case .renPy:
                try await 确保资源([.renpy])
                let resources = try await Task.detached(priority: .userInitiated) {
                    try 网页游戏资源(RenPy游戏根目录: root)
                }.value
                状态 = .网页(resources)
            case .nscripter:
                let interpreter = try await NScripter解释器.载入(
                    游戏根目录: root, 数据文件夹: 视觉小说文件夹中心.数据文件夹(作品: vnID)
                )
                let media = interpreter.资源.全部文件
                try await 确保资源(Self.用到的媒体资源(文件名: media).filter { $0 == .midi音色 })
                状态 = .nscripter(interpreter)
                // 有和原版不一样的地方时先提示，看完再开始，免得声音和开场在提示后面播放
                let ignored = Set(UserDefaults.standard.stringArray(forKey: 不再提示键) ?? [])
                兼容问题 = interpreter.兼容问题.filter { !ignored.contains($0.标识) }
                if 兼容问题.isEmpty { interpreter.开始() } else { 显示兼容提示 = true }
            #if canImport(Siglus)
            case .siglus:
                let data = 视觉小说文件夹中心.数据文件夹(作品: vnID)
                let project = try await Task.detached(priority: .userInitiated) {
                    let project = try Siglus项目目录.准备(游戏根目录: root, 数据文件夹: data)
                    try Siglus运行控制.检查密钥(project)
                    return project
                }.value
                状态 = .siglus(Siglus运行控制(项目目录: project))
            case .帧缓冲:
                try await 确保资源([.字体])
                let data = 视觉小说文件夹中心.数据文件夹(作品: vnID)
                let project = try await Task.detached(priority: .userInitiated) {
                    try 帧缓冲项目目录.准备(游戏根目录: root, 数据文件夹: data)
                }.value
                状态 = .帧缓冲(帧缓冲游戏控制(游戏目录: project, 引擎: recognition.引擎.帧缓冲引擎名))
            #endif
            #if canImport(KiriKiri)
            case .yuris:
                let names = await Task.detached(priority: .userInitiated) {
                    let packed = YURIS资源库(根目录: root).封包文件名
                    let walker = FileManager.default.enumerator(atPath: root.path)
                    let loose = (walker?.allObjects as? [String]) ?? []
                    return packed + loose
                }.value
                try await 确保资源(Self.用到的媒体资源(文件名: names))
                let saves = 视觉小说文件夹中心.数据文件夹(作品: vnID).appending(path: "YURIS", directoryHint: .isDirectory)
                try? FileManager.default.createDirectory(at: saves, withIntermediateDirectories: true)
                let media = MacYURIS媒体()
                状态 = .yuris(YURIS运行控制(游戏目录: root, 存档目录: saves, 媒体: media), media)
            #endif
            default:
                throw 视觉小说运行错误.暂不支持(recognition.引擎)
            }
            视觉小说游玩记录.shared.开始(作品: vnID)
            // 之前没传上去的游玩时间趁这时重试
            Task { await 视觉小说游玩记录.shared.上传() }
        } catch is CancellationError {
            return
        } catch {
            状态 = .错误(error.localizedDescription)
        }
    }

    private var 资源下载大小文本: String {
        推荐模型下载状态.文件大小文本(缺少的资源.reduce(0) { $0 + $1.信息.下载大小 })
    }

    private var 缺少的资源名称: String {
        ListFormatter.localizedString(byJoining: 缺少的资源.map(\.显示名称))
    }

    private func 回答资源提示(_ answer: Bool) {
        资源提示回答?.resume(returning: answer)
        资源提示回答 = nil
    }

    private func 等待回答(_ show: () -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            资源提示回答 = continuation
            show()
        }
    }

    /// 缺少资源时提示下载。选择取消就关闭窗口
    private func 确保资源(_ packs: [视觉小说运行资源包]) async throws {
        let missing = 视觉小说运行资源.缺少(packs)
        guard !missing.isEmpty else { return }
        缺少的资源 = missing
        guard await 等待回答({ 显示资源提示 = true }) else {
            关闭窗口()
            throw CancellationError()
        }
        while true {
            let previous = 状态
            状态 = .下载资源
            do {
                try await 资源下载.下载(missing)
                状态 = previous
                return
            } catch 视觉小说运行资源.错误.空间不足(let bytes) {
                状态 = previous
                _ = await 等待回答({ 空间不足说明 = 视觉小说运行资源.错误.空间不足(需要: bytes).errorDescription })
                关闭窗口()
                throw CancellationError()
            } catch {
                状态 = previous
                if Task.isCancelled { throw CancellationError() }
                guard await 等待回答({ 资源下载错误 = error.localizedDescription }) else {
                    关闭窗口()
                    throw CancellationError()
                }
            }
        }
    }

    /// 只有用到 MIDI 或 Flash 的游戏才需要下载这些资源
    private nonisolated static func 用到的媒体资源(文件名: some Sequence<String>) -> [视觉小说运行资源包] {
        var midi = false, flash = false
        for name in 文件名 {
            switch (name as NSString).pathExtension.lowercased() {
            case "mid", "midi": midi = true
            case "swf": flash = true
            default: break
            }
            if midi && flash { break }
        }
        return (midi ? [.midi音色] : []) + (flash ? [.flash] : [])
    }

    private var 不再提示键: String { "视觉小说运行.不再提示.\(vnID.lowercased())" }

    /// 只记住这次提示的问题；以后文件夹换了、出现新的问题时还会提示。
    private func 不再提示(_ issues: [视觉小说兼容问题]) {
        let ignored = Set(UserDefaults.standard.stringArray(forKey: 不再提示键) ?? []).union(issues.map(\.标识))
        UserDefaults.standard.set(ignored.sorted(), forKey: 不再提示键)
    }

    private func 开始运行() {
        if case .nscripter(let interpreter) = 状态 { interpreter.开始() }
    }

    private func 系统界面关闭() {
        if case .nscripter(let interpreter) = 状态, interpreter.系统请求 != nil {
            interpreter.系统请求完成()
        }
    }

    private func 暂停(_ paused: Bool) {
        switch 状态 {
        case .nscripter(let interpreter): interpreter.进入后台(paused)
        #if canImport(Siglus)
        case .siglus(let control): control.暂停(paused)
        case .帧缓冲(let control): control.暂停(paused)
        #endif
        #if canImport(KiriKiri)
        case .yuris(let control, _): control.暂停(paused)
        #endif
        default: break
        }
    }

    private func 关闭窗口() {
        dismissWindow(id: Mac运行参数.窗口标识, value: 参数)
    }

    private func 结束() {
        回答资源提示(false)
        视觉小说游玩记录.shared.结束()
        if case .nscripter(let interpreter) = 状态 { interpreter.停止() }
        正在访问的文件夹?.stopAccessingSecurityScopedResource()
        正在访问的文件夹 = nil
    }
}
