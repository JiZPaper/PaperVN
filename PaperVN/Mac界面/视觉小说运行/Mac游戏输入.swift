import AppKit
import SwiftUI

/// Mac 上的键盘按键，各引擎再换成自己的编号
enum Mac游戏按键: Equatable {
    case 回车, 空格, 退出, 退格, 删除, 制表, 起始, 结尾, 左, 上, 右, 下, 上页, 下页
    case 控制, 上档, 选项, 命令
    case 字母(Character)
    case 数字(Int)
    case 功能(Int)

    /// 物理键位（NSEvent.keyCode）
    init?(_ event: NSEvent) {
        switch event.keyCode {
        case 36, 76: self = .回车
        case 49: self = .空格
        case 53: self = .退出
        case 51: self = .退格
        case 117: self = .删除
        case 48: self = .制表
        case 115: self = .起始
        case 119: self = .结尾
        case 123: self = .左
        case 126: self = .上
        case 124: self = .右
        case 125: self = .下
        case 116: self = .上页
        case 121: self = .下页
        case 122: self = .功能(1)
        case 120: self = .功能(2)
        case 99: self = .功能(3)
        case 118: self = .功能(4)
        case 96: self = .功能(5)
        case 97: self = .功能(6)
        case 98: self = .功能(7)
        case 100: self = .功能(8)
        case 101: self = .功能(9)
        case 109: self = .功能(10)
        case 103: self = .功能(11)
        case 111: self = .功能(12)
        default:
            guard let character = event.charactersIgnoringModifiers?.uppercased().first, character.isASCII else { return nil }
            if let digit = character.wholeNumberValue {
                self = .数字(digit)
            } else if character.isLetter {
                self = .字母(character)
            } else {
                return nil
            }
        }
    }

    /// Windows 的虚拟键码（SiglusEngine 用）
    var 虚拟键码: Int32? {
        switch self {
        case .回车: 0x0D
        case .空格: 0x20
        case .退出: 0x1B
        case .退格: 0x08
        case .删除: 0x2E
        case .制表: 0x09
        case .起始: 0x24
        case .结尾: 0x23
        case .左: 0x25
        case .上: 0x26
        case .右: 0x27
        case .下: 0x28
        case .上页: 0x21
        case .下页: 0x22
        case .控制: 0x11
        case .上档: 0x10
        case .选项: 0x12
        case .命令: 0x5B
        case .字母(let character): character.asciiValue.map(Int32.init)
        case .数字(let digit): 0x30 + Int32(digit)
        case .功能(let number): 0x6F + Int32(number)
        }
    }
}

/// 游戏画面要收鼠标左右键、滚轮和键盘，SwiftUI 的手势拿不到右键和按键松开，所以输入走一层很薄的 NSView。
/// 坐标原点在左上角，和游戏一致。子类覆盖 鼠标移动、鼠标按键、滚轮、按键。
class Mac游戏画面视图: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var 跟踪区域: NSTrackingArea?
    private var 滚动累计: CGFloat = 0
    private var 按下的修饰键: Set<Int> = []

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let 跟踪区域 { removeTrackingArea(跟踪区域) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        跟踪区域 = area
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // 游戏一出现就接收键盘
        window?.makeFirstResponder(self)
    }

    // MARK: 子类覆盖

    /// point：视图坐标（点）
    func 鼠标移动(_ point: CGPoint) {}
    /// button：0 左键、1 右键、2 中键
    func 鼠标按键(_ button: Int, 按下: Bool, _ point: CGPoint) {}
    /// 向上滚一格是 +1
    func 滚轮(_ 格数: Int) {}
    func 按键(_ key: Mac游戏按键, 按下: Bool) {}

    // MARK: 鼠标

    private func 位置(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    override func mouseMoved(with event: NSEvent) { 鼠标移动(位置(event)) }
    override func mouseDragged(with event: NSEvent) { 鼠标移动(位置(event)) }
    override func rightMouseDragged(with event: NSEvent) { 鼠标移动(位置(event)) }
    override func otherMouseDragged(with event: NSEvent) { 鼠标移动(位置(event)) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        鼠标按键(0, 按下: true, 位置(event))
    }
    override func mouseUp(with event: NSEvent) { 鼠标按键(0, 按下: false, 位置(event)) }
    override func rightMouseDown(with event: NSEvent) { 鼠标按键(1, 按下: true, 位置(event)) }
    override func rightMouseUp(with event: NSEvent) { 鼠标按键(1, 按下: false, 位置(event)) }
    override func otherMouseDown(with event: NSEvent) { 鼠标按键(2, 按下: true, 位置(event)) }
    override func otherMouseUp(with event: NSEvent) { 鼠标按键(2, 按下: false, 位置(event)) }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        if event.hasPreciseScrollingDeltas {
            // 触控板：滑过一段距离才算一格，免得一次轻扫翻好几页
            if event.phase == .began { 滚动累计 = 0 }
            滚动累计 += delta
            while abs(滚动累计) >= 40 {
                滚轮(滚动累计 > 0 ? 1 : -1)
                滚动累计 -= 滚动累计 > 0 ? 40 : -40
            }
        } else if delta != 0 {
            滚轮(delta > 0 ? 1 : -1)
        }
    }

    // MARK: 键盘

    override func keyDown(with event: NSEvent) {
        // ⌘ 组合键留给菜单（例如 ⌘W、⌘Q）
        guard !event.modifierFlags.contains(.command), let key = Mac游戏按键(event) else {
            super.keyDown(with: event)
            return
        }
        按键(key, 按下: true)
    }

    override func keyUp(with event: NSEvent) {
        guard !event.modifierFlags.contains(.command), let key = Mac游戏按键(event) else {
            super.keyUp(with: event)
            return
        }
        按键(key, 按下: false)
    }

    override func flagsChanged(with event: NSEvent) {
        let key: Mac游戏按键
        let flag: NSEvent.ModifierFlags
        switch event.keyCode {
        case 59, 62: (key, flag) = (.控制, .control)
        case 56, 60: (key, flag) = (.上档, .shift)
        case 58, 61: (key, flag) = (.选项, .option)
        default:
            super.flagsChanged(with: event)
            return
        }
        let code = Int(event.keyCode)
        let down = event.modifierFlags.contains(flag) && !按下的修饰键.contains(code)
        if down {
            按下的修饰键.insert(code)
        } else {
            按下的修饰键.remove(code)
        }
        按键(key, 按下: down)
    }

    /// 画面按比例居中时，视图坐标换成画面坐标
    static func 换算(_ point: CGPoint, 视图: CGSize, 画面: CGSize) -> CGPoint? {
        guard 画面.width > 0, 画面.height > 0, 视图.width > 0, 视图.height > 0 else { return nil }
        let scale = min(视图.width / 画面.width, 视图.height / 画面.height)
        let x = (视图.width - 画面.width * scale) / 2
        let y = (视图.height - 画面.height * scale) / 2
        return CGPoint(x: (point.x - x) / scale, y: (point.y - y) / scale)
    }
}

/// 画面由 SwiftUI 绘制的引擎（NScripter、YU-RIS）：盖在画面上、只收输入的透明层，事件交给闭包。
struct Mac游戏输入层: NSViewRepresentable {
    var 移动: (CGPoint) -> Void = { _ in }
    var 鼠标: (_ button: Int, _ 按下: Bool, _ point: CGPoint) -> Void = { _, _, _ in }
    var 滚轮: (Int) -> Void = { _ in }
    var 按键: (Mac游戏按键, Bool) -> Void = { _, _ in }

    func makeNSView(context: Context) -> 输入视图 {
        let view = 输入视图()
        view.处理 = self
        return view
    }

    func updateNSView(_ view: 输入视图, context: Context) {
        view.处理 = self
    }

    final class 输入视图: Mac游戏画面视图 {
        var 处理: Mac游戏输入层?
        override func 鼠标移动(_ point: CGPoint) { 处理?.移动(point) }
        override func 鼠标按键(_ button: Int, 按下: Bool, _ point: CGPoint) { 处理?.鼠标(button, 按下, point) }
        override func 滚轮(_ 格数: Int) { 处理?.滚轮(格数) }
        override func 按键(_ key: Mac游戏按键, 按下: Bool) { 处理?.按键(key, 按下) }
    }
}
