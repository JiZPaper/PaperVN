import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// 设备类别判断。Mac 版沿用 iPad 的宽屏布局，所以“宽屏设备”在 iPad 和 Mac 上都成立。
nonisolated enum 平台 {
    static var 是Mac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    @MainActor static var 是iPhone: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    @MainActor static var 是iPad: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    /// iPad 或 Mac：用侧边栏、多列、横向书架等宽屏布局。
    @MainActor static var 宽屏设备: Bool { 是iPad || 是Mac }

    /// 例如“iOS 27.1”“macOS 27.0”，用于诊断与反馈。
    @MainActor static var 系统名称: String {
        #if os(iOS)
        UIDevice.current.systemName
        #else
        "macOS"
        #endif
    }

    @MainActor static var 系统版本: String {
        #if os(iOS)
        UIDevice.current.systemVersion
        #else
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.patchVersion == 0 ? "\(v.majorVersion).\(v.minorVersion)" : "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        #endif
    }

    /// “iPhone”“iPad”“Mac”，跟系统的本地化机型名称一致。
    @MainActor static var 本地化机型: String {
        #if os(iOS)
        UIDevice.current.localizedModel
        #else
        "Mac"
        #endif
    }

    /// 拷贝纯文本到剪贴板。
    @MainActor static func 拷贝(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    /// 读剪贴板里的纯文本。
    @MainActor static var 剪贴板文本: String? {
        #if os(iOS)
        UIPasteboard.general.string
        #else
        NSPasteboard.general.string(forType: .string)
        #endif
    }

    /// 让旁白读出一段提示。
    @MainActor static func 旁白播报(_ text: String) {
        #if os(iOS)
        UIAccessibility.post(notification: .announcement, argument: text)
        #else
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
        #endif
    }

    /// 系统里有没有这个 SF Symbol。
    static func 有系统符号(_ name: String) -> Bool {
        #if os(iOS)
        UIImage(systemName: name) != nil
        #else
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        #endif
    }
}

#if os(macOS)
/// macOS 上用 NSImage 代替 UIImage：缓存、解码等只需要 CGImage 与尺寸的代码直接共用。
typealias UIImage = NSImage
typealias UIColor = NSColor

extension NSImage {
    convenience init(cgImage: CGImage) {
        self.init(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    /// 与 UIImage.cgImage 一样取出位图。
    var cgImage: CGImage? {
        var rect = CGRect(origin: .zero, size: size)
        return cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    /// NSImage 的尺寸以点计算，位图本身可能更大；取位图的缩放倍数。
    var scale: CGFloat {
        guard let cg = cgImage, size.width > 0 else { return 1 }
        return CGFloat(cg.width) / size.width
    }

    /// 与 UIImage.byPreparingForDisplay() 对应：在后台把图片解码成位图，显示时不用再在主线程解码。
    nonisolated func byPreparingForDisplay() async -> NSImage? {
        var rect = CGRect(origin: .zero, size: size)
        guard let source = cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let pointSize = size
        return await Task.detached(priority: .userInitiated) { () -> NSImage? in
            guard let context = CGContext(
                data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return nil }
            context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
            guard let decoded = context.makeImage() else { return nil }
            return NSImage(cgImage: decoded, size: pointSize)
        }.value
    }

    /// 与 UIImage.pngData() 对应。
    func pngData() -> Data? {
        guard let cg = cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }

    /// 与 UIImage.jpegData(compressionQuality:) 对应。
    func jpegData(compressionQuality: CGFloat) -> Data? {
        guard let cg = cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: compressionQuality])
    }
}

extension NSColor {
    /// 按深浅模式取不同颜色（对应 iOS 的动态 UIColor）。
    fileprivate static func 动态(_ light: UInt32, _ dark: UInt32) -> NSColor {
        func color(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? color(dark) : color(light)
        }
    }

    // iOS 的系统背景层级在 Mac 上对应窗口背景与控件背景
    static var systemBackground: NSColor { .windowBackgroundColor }
    static var secondarySystemBackground: NSColor { .controlBackgroundColor }
    static var systemGroupedBackground: NSColor { .windowBackgroundColor }
    static var secondarySystemGroupedBackground: NSColor { .controlBackgroundColor }

    // iOS 的系统灰色（数值与 iOS 一致）
    static var systemGray2: NSColor { 动态(0xAEAEB2, 0x636366) }
    static var systemGray3: NSColor { 动态(0xC7C7CC, 0x48484A) }
    static var systemGray4: NSColor { 动态(0xD1D1D6, 0x3A3A3C) }
    static var systemGray5: NSColor { 动态(0xE5E5EA, 0x2C2C2E) }
    static var systemGray6: NSColor { 动态(0xF2F2F7, 0x1C1C1E) }
}

extension Image {
    /// 与 iOS 的 Image(uiImage:) 对应。
    init(uiImage: NSImage) {
        self.init(nsImage: uiImage)
    }
}

extension Color {
    /// 与 iOS 的 Color(uiColor:) 对应。
    init(uiColor: NSColor) {
        self.init(nsColor: uiColor)
    }
}
#endif
