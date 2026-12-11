import AppKit
import SwiftUI

/// 搜索：和“音乐”App 一样，选中 Sidebar 里的“搜索”后，搜索框在窗口工具栏中间。
/// 没有搜索词时是搜索首页（最近搜索、浏览类别、本季新番、热门标签、热门作品）；
/// 有搜索词时用系统的搜索范围切换“全部”和单独一类，单独一类时可以切换网格或列表（表格）。
/// 和 iOS 一样完全在设备上搜索（Paper智能的名称库）：每次键入都立即搜索，不向 VNDB 或各平台搜索，
/// 结果卡片的内容也来自名称库，只有封面联网读取。“全部”和单独一类都来自同一份智能搜索结果。
/// 只显示“显示类型”里打开的作品类型（作品类型显示设置），和 iOS 一样。
struct Mac搜索页面: View, Equatable {
    @Binding var searchText: String

    /// 主窗口里别的状态（同步、账户等）变化时不重绘这一层：输入法组字时重绘会让系统把绑定里的旧文字写回搜索框，
    /// 打断组字。绑定读的是主窗口里同一份文字，跳过重绘不会读到旧值；这一层自己的状态变化照常重绘
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { true }

    enum 范围: Hashable {
        case all, visualNovel, character, work(作品类型)

        var 是作品: Bool { if case .work = self { true } else { false } }
    }

    /// 不用 @ObservedObject：记录最近搜索时这一层（挂着搜索框）不能跟着重绘，否则在输入法组字时
    /// 按 Return（上屏）会让系统把绑定里的旧文字写回搜索框，前面的词被选中、候选窗口消失
    private var 最近: 最近搜索记录 { .shared }
    @ObservedObject private var senkou = PaperVNSenkou中心.shared
    @AppStorage(作品类型显示设置.键(.visualNovel)) private var 显示视觉小说 = true
    @AppStorage(作品类型显示设置.键(.anime)) private var 显示动画 = true
    @AppStorage(作品类型显示设置.键(.manga)) private var 显示漫画 = true
    @AppStorage(作品类型显示设置.键(.lightNovel)) private var 显示轻小说 = true
    @State private var 范围选择: 范围 = .all
    @AppStorage(App设置键.macSearchLayout) private var 布局: Mac显示方式 = .grid
    @FocusState private var 搜索框聚焦: Bool

    /// 已经上屏的文字（`.searchable` 的绑定）。这一层只看它：输入法组字时这一层不能重绘，
    /// 否则系统会把绑定里的文字（还没有组字的部分）写回搜索框，正在组的字被提前上屏，
    /// 按下 Return 时前面的字被选中、同一个词在光标右边再出现一遍。组字中的文字只在 `Mac搜索内容` 里用
    private var 已上屏关键词: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// 搜索框里有没有文字（包括输入法还没上屏的）：由内层告诉这一层，只在有无之间变化时更新，
    /// 用来决定显示搜索范围和显示方式（组字时也显示分类）
    @State private var 有输入文字 = false

    private var 作品类型们: [作品类型] {
        guard !senkou.隐藏延迟免费功能 else { return [] }
        return [(作品类型.anime, 显示动画), (.manga, 显示漫画), (.lightNovel, 显示轻小说)].filter(\.1).map(\.0)
    }

    /// SwiftUI 的搜索框（SearchTextView）在 keyDown 里自己处理 Return：先全选文字，再交给输入法。
    /// 所以用输入法组字时按 Return 上屏，前面的字会被全选、候选窗口消失（诊断日志的调用栈确认了这一点）。
    /// 这里在按键到达搜索框之前处理：
    /// - 正在组字：按键直接交给输入法（不经过 SearchTextView），上屏、选词都不受影响；
    /// - 没有组字时的 Return：结果是边打边出的，Return 没有别的用处，拦下并记为最近搜索，不让它全选
    @State private var Return监视器: Any?

    private func 开始拦截Return() {
        guard Return监视器 == nil else { return }
        Return监视器 = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let editor = event.window?.firstResponder as? NSTextView, editor.isFieldEditor,
                  let field = editor.delegate as? NSSearchField,
                  field.placeholderString == Mac搜索内容.搜索提示(senkou: PaperVNSenkou中心.shared) else { return event }
            if editor.hasMarkedText() {
                return editor.inputContext?.handleEvent(event) == true ? nil : event
            }
            guard event.keyCode == 36 || event.keyCode == 76, // Return、小键盘 Enter
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return event }
            最近搜索记录.shared.记录(editor.string.trimmingCharacters(in: .whitespacesAndNewlines))
            return nil
        }
    }

    private func 停止拦截Return() {
        if let Return监视器 { NSEvent.removeMonitor(Return监视器) }
        Return监视器 = nil
    }

    var body: some View {
        Mac搜索内容(searchText: $searchText, 范围选择: $范围选择, 有输入文字: $有输入文字)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .navigationTitle("搜索")
            // 与“音乐”App 相同：搜索页不显示标题，工具栏中间就是搜索框
            .toolbar(removing: .title)
            .searchable(text: $searchText, placement: .toolbarPrincipal, prompt: Text(Mac搜索内容.搜索提示(senkou: senkou)))
            .searchFocused($搜索框聚焦)
            // 和“音乐”App 一样，范围用系统的搜索范围（挂在内层的结果上系统不认，只能挂在这里）。
            // 系统的“输入文字后出现”只认已上屏的文字，输入法组字时不出现；“搜索框激活时出现”在首页也会留出一条空白。
            // 所以框里有文字（包括还没上屏的）时用“激活时出现”，没有文字时用“输入文字后出现”，并且只在有文字时给选项
            .searchScopes($范围选择, activation: 有输入文字 ? .onSearchPresentation : .onTextEntry) {
                if 有输入文字 {
                    Text("全部").tag(范围.all)
                    if 显示视觉小说 {
                        Text("视觉小说").tag(范围.visualNovel)
                        Text("角色").tag(范围.character)
                    }
                    ForEach(作品类型们) { type in
                        Text(verbatim: type.localizedTitle).tag(范围.work(type))
                    }
                }
            }
            .onChange(of: 有输入文字) { _, has in
                if !has { 范围选择 = .all }
            }
            // 按下 Return、或从结果打开详情页时记为最近搜索
            // 推迟到这次按键处理完（输入法上屏、绑定更新）之后再记录
            .onAppear {
                搜索框聚焦 = true
                开始拦截Return()
            }
            .onDisappear {
                停止拦截Return()
                最近.记录(已上屏关键词)
            }
            .toolbar {
                if 有输入文字, 范围选择 == .visualNovel || 范围选择.是作品 {
                    ToolbarItem(placement: .primaryAction) {
                        Mac显示方式选择(方式: $布局)
                    }
                }
            }
    }
}

/// 搜索页的内容（首页或结果）。输入法组字中的文字、搜索结果都只让这一层重绘，见 `Mac搜索页面.已上屏关键词`
private struct Mac搜索内容: View {
    @Binding var searchText: String
    @Binding var 范围选择: Mac搜索页面.范围
    @Binding var 有输入文字: Bool

    typealias 范围 = Mac搜索页面.范围

    /// Paper智能：设备端的智能搜索模型（和 iPad 的综合搜索相同）
    @StateObject private var smart = 智能搜索视图模型()
    @State private var 智能搜索模型 = 智能搜索模型下载状态.shared
    @ObservedObject private var senkou = PaperVNSenkou中心.shared
    @作品列表标题偏好读取 private var 标题偏好
    @Mac内容安全设置读取 private var 安全
    @AppStorage(作品类型显示设置.键(.visualNovel)) private var 显示视觉小说 = true
    @AppStorage(作品类型显示设置.键(.anime)) private var 显示动画 = true
    @AppStorage(作品类型显示设置.键(.manga)) private var 显示漫画 = true
    @AppStorage(作品类型显示设置.键(.lightNovel)) private var 显示轻小说 = true
    @AppStorage(App设置键.macSearchLayout) private var 布局: Mac显示方式 = .grid

    /// 输入法还没上屏的拼音、假名（`.searchable` 的绑定要等上屏才更新）：搜索框里显示的全部文字和绑定不同时才有值
    @State private var 输入中文本: String?

    /// 用来搜索的文字：输入法还没上屏时也按搜索框里显示的文字搜索，边拼写边出结果（和 iOS 相同）
    private var 关键词: String { (输入中文本 ?? searchText).trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 和 iOS 的搜索框相同：只列出“显示类型”里打开的作品类型
    static func 搜索提示(senkou: PaperVNSenkou中心) -> String {
        var types = 作品类型显示设置.已启用类型()
        if senkou.隐藏延迟免费功能 { types = types.intersection([.visualNovel]) }
        let ordered = [作品类型.visualNovel, .anime, .manga, .lightNovel].filter(types.contains)
        guard ordered.count < 作品类型.allCases.count else { return String(localized: "视觉小说、动画、漫画与轻小说") }
        return ListFormatter.localizedString(byJoining: ordered.map(\.localizedTitle))
    }

    /// 单独一类、列表显示方式时的表格；载入中、失败、无结果仍按网格页面的样式显示
    private var 列表结果: AnyView? {
        switch 范围选择 {
        case .visualNovel where 本地状态(本地视觉小说.count) == .loaded:
            let rows = 本地视觉小说.map { item in
                Mac作品表格行(
                    id: item.id, 内容: 作品列表行内容(item, 主标题: 标题(item), 标题: 标题偏好),
                    封面: item.image?.url, 色情: item.image?.sexual, 暴力: item.image?.violence,
                    额外限制: 安全.视觉小说需要限制(item) && !安全.图片需要限制(sexual: item.image?.sexual, violence: item.image?.violence),
                    路由: .视觉小说(.init(item))
                )
            }
            return AnyView(Mac作品表格(行们: rows))
        case let .work(type) where !作品(type).isEmpty && !正在搜索作品:
            let rows = 作品(type).map { item in
                Mac作品表格行(
                    id: item.id, 内容: 作品列表行内容(item, 标题: 标题偏好), 封面: item.封面,
                    额外限制: item.成人内容 && 安全.色情标签需要限制(true), 路由: item.Mac路由值
                )
            }
            return AnyView(Mac作品表格(行们: rows))
        default:
            return nil
        }
    }

    private var 作品类型们: [作品类型] {
        guard !senkou.隐藏延迟免费功能 else { return [] }
        return [(作品类型.anime, 显示动画), (.manga, 显示漫画), (.lightNovel, 显示轻小说)].filter(\.1).map(\.0)
    }

    // 单独一类的结果：智能搜索结果里这一类的条目，按相关程度排列
    private var 本地视觉小说: [视觉小说搜索结果] {
        smart.结果集.命中.filter { $0.类型 == .视觉小说 }.compactMap { smart.作品[$0.编号] }
    }

    private var 本地角色: [角色搜索结果] {
        smart.结果集.命中.filter { $0.类型 == .角色 }.compactMap { smart.角色[$0.编号] }
    }

    private var 正在搜索作品: Bool { smart.正在搜索 }

    private func 作品(_ type: 作品类型) -> [作品搜索结果] {
        smart.结果集.命中.compactMap { smart.动画漫画[$0.编号] }
            .filter { $0.类型 == type && 作品搜索结果.可导入(格式: $0.格式) != false }
    }

    /// 第一次出过结果之后再改关键词，不回到载入中：继续显示上一次的结果，新结果出来后直接替换（和 iOS 相同）
    private func 本地状态(_ 数量: Int) -> 搜索视图模型.页面状态 {
        guard !smart.已显示过结果 else { return 数量 == 0 ? .empty : .loaded }
        return smart.正在搜索 ? .loading : (数量 == 0 ? .empty : .loaded)
    }

    var body: some View {
        Group {
            if 关键词.isEmpty {
                Mac搜索首页(搜索: { searchText = $0 }, 类别: 浏览类别)
            } else {
                搜索结果
            }
        }
        // 输入法组字时搜索框的编辑器不发“文字已改变”，但每次组字都会改变选中范围，这时它的文字已经包含还没上屏的部分。
        // 只读来搜索、不写回绑定（写回会打断输入法）；上屏后绑定更新，再改用上屏的文字
        .onReceive(NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)) { note in
            更新输入中文本(note.object as? NSTextView)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSText.didChangeNotification)) { note in
            更新输入中文本(note.object as? NSTextView)
        }
        .onChange(of: searchText) { _, _ in 输入中文本 = nil }
        .onChange(of: 关键词.isEmpty, initial: true) { _, isEmpty in
            if 有输入文字 == isEmpty { 有输入文字 = !isEmpty }
        }
        // 每次键入都立即在设备上搜索（不等停顿）
        .onChange(of: 关键词, initial: true) { _, 新 in
            smart.更新(关键词: 新, 可用: 智能搜索模型.isModelAvailable, 筛选: .init())
        }
        .task { 智能搜索模型.refresh() }
        #if DEBUG
        // 调试用：`-MacTypeSample "needy girl"`：在进程内合成按键（经过当前的输入法），最后按 Return，每步把搜索框状态写进日志
        .task {
            guard let sample = UserDefaults.standard.string(forKey: "MacTypeSample") else { return }
            try? await Task.sleep(for: .seconds(6))
            let codes: [Character: UInt16] = [
                "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
                "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
                " ": 49, "\r": 36,
            ]
            @MainActor func 状态(_ step: String) {
                let line: String
                if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
                    line = "\(step) 文字=「\(editor.string)」 选中=\(NSStringFromRange(editor.selectedRange())) 组字=\(editor.hasMarkedText() ? NSStringFromRange(editor.markedRange()) : "无") 绑定=「\(searchText)」\n"
                } else {
                    line = "\(step) 第一响应者不是文字视图：\(String(describing: NSApp.keyWindow?.firstResponder))\n"
                }
                let url = URL(fileURLWithPath: "/tmp/papervn-按键测试.log")
                if let handle = try? FileHandle(forWritingTo: url) {
                    handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
                } else {
                    try? line.write(to: url, atomically: true, encoding: .utf8)
                }
            }
            状态("开始 输入法=\(NSTextInputContext.current?.selectedKeyboardInputSource ?? "无")")
            for character in sample + "\r" {
                guard let code = codes[character] else { continue }
                let chars = String(character)
                guard let window = NSApp.keyWindow else { continue }
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, characters: chars,
                                                    charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
                        NSApp.postEvent(event, atStart: false)
                    }
                }
                try? await Task.sleep(for: .milliseconds(400))
                状态(character == "\r" ? "Return" : chars)
            }
            try? await Task.sleep(for: .seconds(1))
            状态("结束")
        }
        // 调试用：`-MacIMESim YES`：照输入法的调用顺序模拟“needy girl”：上屏“needy ”后马上组字“g…girl”，再按 Return 上屏
        .task {
            guard UserDefaults.standard.bool(forKey: "MacIMESim") else { return }
            try? await Task.sleep(for: .seconds(6))
            @MainActor func log(_ step: String) {
                let editor = NSApp.keyWindow?.firstResponder as? NSTextView
                let line = editor.map { "\(step) 文字=「\($0.string)」 选中=\(NSStringFromRange($0.selectedRange())) 组字=\($0.hasMarkedText() ? NSStringFromRange($0.markedRange()) : "无") 绑定=「\(searchText)」\n" } ?? "\(step) 没有编辑器\n"
                let url = URL(fileURLWithPath: "/tmp/papervn-按键测试.log")
                if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() } else { try? line.write(to: url, atomically: true, encoding: .utf8) }
            }
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor else { log("没有搜索框焦点"); return }
            let none = NSRange(location: NSNotFound, length: 0)
            for (i, part) in ["n", "ne", "nee", "need", "needy"].enumerated() {
                editor.setMarkedText(part, selectedRange: NSRange(location: part.count, length: 0), replacementRange: none)
                try? await Task.sleep(for: .milliseconds(120))
                log("组字\(i) \(part)")
            }
            editor.insertText("needy ", replacementRange: none)
            log("上屏 needy")
            // 和打字一样快：上屏后几十毫秒就开始下一个词的组字（这时界面的更新可能还没处理完）
            for part in ["g", "gi", "gir", "girl"] {
                try? await Task.sleep(for: .milliseconds(30))
                editor.setMarkedText(part, selectedRange: NSRange(location: part.count, length: 0), replacementRange: none)
                log("组字 \(part) 立即")
                try? await Task.sleep(for: .milliseconds(120))
                log("组字 \(part) 稍后")
            }
            editor.insertText("girl", replacementRange: none)
            log("Return 上屏 girl")
            try? await Task.sleep(for: .seconds(1))
            log("结束")
        }
        // 调试用：`-MacMarkedTextSample ばけ`：打开搜索后把这段文字作为输入法还没上屏的文字放进搜索框
        .task {
            guard let sample = UserDefaults.standard.string(forKey: "MacMarkedTextSample") else { return }
            try? await Task.sleep(for: .seconds(2))
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor else { return }
            // 一个字一个字地组字（和真的输入法一样，每次都替换整段还没上屏的文字）
            let chars = Array(sample)
            for count in 1...chars.count {
                let partial = String(chars.prefix(count))
                editor.setMarkedText(partial, selectedRange: NSRange(location: (partial as NSString).length, length: 0),
                                     replacementRange: NSRange(location: NSNotFound, length: 0))
                try? await Task.sleep(for: .milliseconds(300))
            }
            // `-MacMarkedTextCommit YES`：再像按下 Return 一样上屏，把搜索框里最后的文字写进日志
            guard UserDefaults.standard.bool(forKey: "MacMarkedTextCommit") else { return }
            try? await Task.sleep(for: .seconds(1))
            editor.insertText(sample, replacementRange: NSRange(location: NSNotFound, length: 0))
            try? await Task.sleep(for: .seconds(1))
            NSLog("[输入法测试] 上屏后搜索框：%@", editor.string)
            if let field = editor.delegate as? NSSearchField { NSLog("[输入法测试] 搜索框 stringValue：%@", field.stringValue) }
        }
        #endif
    }

    /// 只处理这个页面的搜索框（工具栏里的搜索框，占位文字就是这一页的提示）
    /// 有搜索词时的结果：“全部”是综合结果，单独一类是网格或表格
    @ViewBuilder
    private var 搜索结果: some View {
        if 范围选择 == .all {
            Mac综合搜索结果(
                条目: 综合条目,
                正在载入: 综合正在载入 || 首次准备,
                正在加载下一页: false,
                加载更多: {},
                相关编号: 与搜索词相关的编号,
                名次: 智能搜索名次,
                有最佳结果: 有最佳结果,
                正在首次准备: 首次准备
            )
        } else if 布局 == .list, let 表格 = 列表结果 {
            表格
        } else {
            ScrollView {
                结果
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// 组字中每个字都立刻按搜索框里显示的文字搜索（和上屏后一样）
    private func 更新输入中文本(_ textView: NSTextView?) {
        guard let textView, textView.isFieldEditor,
              let field = textView.delegate as? NSSearchField,
              field.placeholderString == Self.搜索提示(senkou: senkou) else { return }
        let 显示文字 = textView.string
        let 新值: String? = 显示文字 == searchText ? nil : 显示文字
        if 新值 != 输入中文本 { 输入中文本 = 新值 }
    }

    // MARK: 综合搜索（“全部”）

    /// 和 iPad 相同：按 Paper智能的相关程度排列
    private var 综合条目: [综合搜索条目] {
        var 输入 = 综合搜索合并.输入()
        输入.按相关程度 = true
        输入.查询 = 关键词
        let 命中 = smart.结果集.命中
        输入.智能搜索命中 = 命中
        输入.制作人员 = smart.制作人员
        输入.会社 = smart.会社
        for 项 in 命中 {
            if let 所属 = 项.所属作品 { 输入.角色所属[项.编号] = 所属 }
        }
        let 隐藏 = 安全.method == .hidden
        func 可见(_ 作品: 视觉小说搜索结果) -> Bool { !(隐藏 && 安全.视觉小说需要限制(作品)) }
        func 可见(_ 角色: 角色搜索结果) -> Bool { !(隐藏 && 安全.图片需要限制(sexual: 角色.image?.sexual, violence: 角色.image?.violence)) }
        for (编号, 作品) in smart.作品 where 可见(作品) { 输入.作品[编号] = 作品 }
        for (编号, 角色) in smart.角色 where 可见(角色) { 输入.角色[编号] = 角色 }
        // 平台标明的成人作品：限制方式为“隐藏”时不显示，否则模糊封面
        for (编号, 作品) in smart.动画漫画 where !(隐藏 && 作品.成人内容 && 安全.色情标签需要限制(true)) {
            输入.动画漫画[编号] = 作品
        }
        输入.作品系列 = smart.作品系列
        输入.偏好 = smart.偏好
        输入.企划 = smart.企划
        输入.企划补充 = smart.企划补充
        // “显示类型”里关闭的作品类型不显示；角色、会社、制作人员都来自 VNDB，随视觉小说开关
        var types = 作品类型显示设置.已启用类型()
        if senkou.隐藏延迟免费功能 { types = types.intersection([.visualNovel]) }
        return 综合搜索合并.合并(输入).compactMap { item -> 综合搜索条目? in
            switch item {
            case var .动画漫画(组):
                guard types.contains(组.作品.类型) else { return nil }
                组.同系列 = 组.同系列.filter { types.contains($0.类型) }
                return .动画漫画(组)
            default:
                return types.contains(.visualNovel) ? item : nil
            }
        }
    }

    /// 名字和搜索词对得上的条目：智能搜索判断名字匹配的（只因为是角色的所属作品而补进来的不算）
    private var 与搜索词相关的编号: Set<String> {
        Set(smart.结果集.命中.filter(\.名称匹配).map(\.编号))
    }

    private var 智能搜索名次: [String: Int] {
        var 名次: [String: Int] = [:]
        for (序号, 命中) in smart.结果集.命中.enumerated() where 名次[命中.编号] == nil { 名次[命中.编号] = 序号 }
        return 名次
    }

    /// 智能搜索（含系列）完成后才显示结果，免得结果出来后又重新排列；搜索在设备上，通常一瞬间就完成
    /// 第一次使用、还没有智能搜索索引。调试用：`-MacSearchPreparingSample YES` 一直显示“正在准备智能搜索…”
    private var 首次准备: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "MacSearchPreparingSample") { return true }
        #endif
        return 智能搜索模型.正在首次准备
    }

    private var 综合正在载入: Bool {
        // 第一次出过结果之后再改关键词，继续显示上一次的结果，不回到骨架（和 iOS 相同）
        guard !smart.已显示过结果 else { return false }
        return smart.正在搜索
            || smart.系列待补充(smart.结果集.命中.filter { $0.类型 == .视觉小说 }.map(\.编号))
    }

    // MARK: 结果

    @ViewBuilder
    private var 结果: some View {
        switch 范围选择 {
        case .all:
            VStack(alignment: .leading, spacing: 32) {
                if 显示视觉小说 {
                    视觉小说区(限制: 12)
                    角色区(限制: 12)
                }
                ForEach(作品类型们) { type in
                    作品区(type, 限制: 12)
                }
            }
        case .visualNovel:
            视觉小说区(限制: nil)
        case .character:
            角色区(限制: nil)
        case let .work(type):
            作品区(type, 限制: nil)
        }
    }

    private func 视觉小说区(限制: Int?) -> some View {
        let items = 本地视觉小说
        let shown = 限制.map { Array(items.prefix($0)) } ?? items
        return 分区("视觉小说", 状态: 本地状态(items.count), 数量: items.count, 限制: 限制, 范围: .visualNovel) {
            LazyVGrid(columns: Mac网格.作品列, alignment: .leading, spacing: 22) {
                ForEach(shown) { item in
                    NavigationLink(value: Mac路由.视觉小说(.init(item))) {
                        Mac作品卡片(
                            封面: item.image?.url, 色情: item.image?.sexual, 暴力: item.image?.violence,
                            额外限制: 安全.视觉小说需要限制(item) && !安全.图片需要限制(sexual: item.image?.sexual, violence: item.image?.violence),
                            标题: 标题(item), 说明: item.Mac说明
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func 角色区(限制: Int?) -> some View {
        let items = 本地角色
        let shown = 限制.map { Array(items.prefix($0)) } ?? items
        return 分区("角色", 状态: 本地状态(items.count), 数量: items.count, 限制: 限制, 范围: .character) {
            LazyVGrid(columns: Mac网格.角色列, alignment: .leading, spacing: 18) {
                ForEach(shown) { item in
                    NavigationLink(value: Mac路由.角色(.init(id: item.id, 名字: item.name, 原名: item.original, 图片: item.image))) {
                        Mac角色卡片(图片: item.image, 名字: item.name, 原名: item.original)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func 作品区(_ type: 作品类型, 限制: Int?) -> some View {
        let items = 作品(type)
        let shown = 限制.map { Array(items.prefix($0)) } ?? items
        let state: 搜索视图模型.页面状态 = 正在搜索作品 ? .loading : (items.isEmpty ? .empty : .loaded)
        return 分区(LocalizedStringKey(type.localizedTitle), 状态: state, 数量: items.count, 限制: 限制, 范围: .work(type)) {
            LazyVGrid(columns: Mac网格.作品列, alignment: .leading, spacing: 22) {
                ForEach(shown) { item in
                    let titles = 作品标题覆盖.shared.应用(item.多语言标题, 作品键: item.作品键, 类型: item.类型)
                    NavigationLink(value: item.Mac路由值) {
                        Mac作品卡片(
                            封面: item.封面, 额外限制: item.成人内容 && 安全.色情标签需要限制(true),
                            标题: 标题偏好.主标题(titles, 默认: item.标题),
                            说明: item.年份.map(String.init)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func 分区<Content: View>(
        _ title: LocalizedStringKey,
        状态: 搜索视图模型.页面状态,
        数量: Int,
        限制: Int?,
        范围 target: 范围,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        Mac分区(title) {
            if let 限制, 数量 > 限制 {
                Button("显示全部") { 范围选择 = target }
                    .buttonStyle(.link)
            }
        } content: {
            switch 状态 {
            case .idle, .loading:
                if 首次准备 {
                    Mac智能搜索准备提示()
                } else {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
            case .empty:
                Text("无结果")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            case let .failed(message):
                HStack {
                    Text(verbatim: message).foregroundStyle(.secondary)
                    Button("重试") { smart.更新(关键词: 关键词, 可用: 智能搜索模型.isModelAvailable, 筛选: .init()) }
                }
                .frame(maxWidth: .infinity, minHeight: 60)
            case .loaded:
                content()
            }
        }
    }

    // MARK: 搜索首页

    /// 与 iOS 相同：作品类型各一类，再加跨类型的角色、制作人员、会社、标签（在各自页面的筛选里选作品类型）
    private var 浏览类别: [搜索浏览类别] {
        var types = Set(作品类型们)
        if 显示视觉小说 { types.insert(.visualNovel) }
        return 搜索浏览类别.首页类别(已启用: types)
    }

    /// 第一个结果是 Paper智能有把握的（和 iPad 判断“有把握”的阈值相同），并且排在综合结果的第一个
    private var 有最佳结果: Bool {
        guard let 首 = smart.结果集.命中.first, 首.概率 >= 综合搜索合并.有把握概率 else { return false }
        return 综合条目.first?.包含(首.编号) == true
    }

    // MARK: 搜索

    private func 标题(_ item: 视觉小说搜索结果) -> 标题工具.标题结果 {
        let titles = 作品标题覆盖.shared.应用(item.titles, 作品键: 本地资料库条目.视觉小说ID(item.id), 类型: .visualNovel)
        return 标题偏好.主标题(titles, 默认: item.title)
    }
}
