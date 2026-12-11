import SwiftUI

/// 已登录的平台都无法同步这类作品时编辑资料库的提示。
struct 无法编辑资料库提示: ViewModifier {
    /// 不为 nil 时显示提示。
    @Binding var 限制: PaperVNSync中心.资料库编辑限制?

    func body(content: Content) -> some View {
        content.alert(
            "无法编辑资料库",
            isPresented: Binding(get: { 限制 != nil }, set: { if !$0 { 限制 = nil } })
        ) {
            Button("好") {}
        } message: {
            Text(verbatim: 说明)
        }
    }

    /// 新增平台时要检查这里的说明：Bangumi 是单独写的原因，其他平台按 `同步能力.支持的类型` 生成“不支持某类记录”。
    /// 新平台如果是因为别的原因不能同步（例如只能导入），要像 Bangumi 一样单独写一句。
    private var 说明: String {
        guard let 限制 else { return "" }
        let reasons = 限制.无法同步.map { platform -> String in
            if platform == .bangumi {
                return String(localized: "Bangumi番组计划不提供PaperVN所需“从资料库删除”功能对应的API。无法向Bangumi番组计划同步资料库。")
            }
            // 平台不支持记录哪些类型就写哪些，例如 Annict 是“漫画与轻小说”，VNDB 是“动画、漫画与轻小说”
            let types = 作品类型.allCases
                .filter { $0 != .visualNovel && !platform.同步能力.支持的类型.contains($0) }
                .map(\.localizedTitle)
            return String(localized: "\(platform.localizedTitle)不支持\(types.并列)记录。无法向\(platform.localizedTitle)同步资料库。")
        }
        let names = 限制.可登录.map(\.localizedTitle).顿号并列
        return (reasons + [
            String(localized: "请至少登录\(names)之一以编辑资料库。"),
            // 登录了 Paper Account 时资料库随它同步，所有类型都可以编辑（见 需要登录才能编辑）
            String(localized: "你也可以通过登录Paper账户来编辑资料库。"),
        ]).joined()
    }
}

extension [String] {
    /// “动画、漫画与轻小说”的写法。系统列表格式在中文用“和”、在日语不加“と”，所以中文与日语用目录里的“%@与%@”，
    /// 其他语言交给系统（例如英语“A, B, and C”）。
    var 并列: String {
        guard Self.用中日写法 else { return formatted(.list(type: .and).locale(Self.界面语言)) }
        guard let last else { return "" }
        guard count > 1 else { return last }
        return String(localized: "\(dropLast().joined(separator: "、"))与\(last)")
    }

    /// “MyAnimeList、AniList”的写法，只用顿号不加“与”。系统列表格式在中文会加“和”，所以中文与日语直接用“、”，
    /// 其他语言交给系统（例如英语“A, B, and C”）。
    var 顿号并列: String {
        Self.用中日写法 ? joined(separator: "、") : formatted(.list(type: .and).locale(Self.界面语言))
    }

    /// App 实际显示的语言，而不是系统首选语言（两者可能不同，例如系统语言 App 不支持时）。
    private static var 界面语言: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "zh-Hans")
    }

    private static var 用中日写法: Bool {
        ["zh", "ja"].contains(界面语言.language.languageCode?.identifier)
    }
}

extension View {
    func 无法编辑资料库提示(_ 限制: Binding<PaperVNSync中心.资料库编辑限制?>) -> some View {
        modifier(PaperVN.无法编辑资料库提示(限制: 限制))
    }
}
