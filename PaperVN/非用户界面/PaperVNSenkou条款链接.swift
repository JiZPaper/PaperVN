import SwiftUI

/// “服务条款 · 隐私政策 · 恢复订阅”。
struct PaperVNSenkou条款链接: View {
    var 恢复订阅: (() -> Void)?

    private static let privacyPolicyURL = URL(string: "https://papervn.jizpaper.com/PrivacyPolicy.html")!
    private static let termsOfServiceURL = URL(string: "https://papervn.jizpaper.com/TermsOfService.html")!

    var body: some View {
        HStack(spacing: 6) {
            Link(String(localized: "服务条款"), destination: Self.termsOfServiceURL)
            分隔点
            Link(String(localized: "隐私政策"), destination: Self.privacyPolicyURL)
            if let 恢复订阅 {
                分隔点
                Button(String(localized: "恢复订阅"), action: 恢复订阅)
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
            }
        }
        .font(.footnote)
    }

    private var 分隔点: some View {
        Text(verbatim: "·")
            .foregroundStyle(.secondary)
    }
}
