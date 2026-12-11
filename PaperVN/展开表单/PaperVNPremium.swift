import Combine
import Foundation
import OSLog
import StoreKit
import SwiftUI

struct PaperVNPremiumView: View {
    @EnvironmentObject private var store: PaperVNPremiumStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hasAppeared = false
    @State private var 内容宽度: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
            }
            .padding(.horizontal, 24)
            .padding(.top, 48)
            .padding(.bottom, 56)
            .frame(maxWidth: PremiumMetrics.contentWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .平台柔和滚动边缘(for: .bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.平台系统背景.ignoresSafeArea())
        .平台内联导航标题()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            purchaseBar
        }
        .task {
            await store.loadProductIfNeeded()
        }
        // 宽度稳定后再开始入场动画：作为弹窗（尤其是弹窗上的弹窗）出现时宽度会先变化，
        // 立即动画会把文字重新排版也一起动画，文字会斜着飞进来
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { 新宽度 in
            内容宽度 = 新宽度
        }
        .task(id: 内容宽度) {
            guard 内容宽度 > 0 else { return }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            revealContent()
        }
        .alert(
            "购买遇到问题",
            isPresented: Binding(
                get: { store.errorMessage != nil },
                set: { isPresented in
                    if !isPresented { store.clearError() }
                }
            )
        ) {
            Button("好") {
                store.clearError()
            }
        } message: {
            Text(verbatim: store.errorMessage ?? "")
        }
        .tint(PremiumPalette.action)
    }

    private var hero: some View {
        VStack(spacing: 24) {
            PremiumMark()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
                .opacity(hasAppeared ? 1 : 0)
                .scaleEffect(hasAppeared ? 1 : 0.92)
                .animation(
                    revealAnimation(delay: 0.04),
                    value: hasAppeared
                )

            Text("PaperVN Premium")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 8)
                .animation(
                    revealAnimation(delay: 0.12),
                    value: hasAppeared
                )

            Text(
                "我是一名即将进入大学的高中毕业生，当前我的主力机是一台3000元的丐版Mac mini。你的购买将支持我在2028年换一台更好的Mac，并继续认真维护PaperVN。"
            )
            .font(.body)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 520)
            .opacity(hasAppeared ? 1 : 0)
            .offset(y: hasAppeared ? 0 : 8)
            .animation(
                focusAnimation(delay: 0.2),
                value: hasAppeared
            )
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var purchaseBar: some View {
        VStack(spacing: 10) {
            if store.isPurchased {
                purchasedBadge
            } else {
                purchaseButton
            }

            if let message = purchaseStatusMessage {
                purchaseStatus(message)
            }

            purchaseFooter
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 7)
        .frame(maxWidth: PremiumMetrics.purchaseBarWidth)
        .frame(maxWidth: .infinity)
        .opacity(hasAppeared ? 1 : 0)
        .blur(radius: hasAppeared ? 0 : 10)
        .scaleEffect(x: hasAppeared ? 1 : 0.86, y: 1)
        .animation(
            focusAnimation(delay: 0.42),
            value: hasAppeared
        )
    }

    private var purchaseButton: some View {
        Button {
            Task {
                _ = await store.purchase()
            }
        } label: {
            HStack(spacing: 8) {
                if store.isPurchasing || store.isLoadingProduct {
                    ProgressView()
                        .tint(.white)
                        .controlSize(.small)
                        .frame(width: 20, height: 20)
                }

                HStack(spacing: 0) {
                    Text(purchaseButtonTitle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)

                    if let displayPrice = purchaseDisplayPrice {
                        Text(verbatim: "・")

                        Text(verbatim: displayPrice)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
            }
            .font(.headline)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22)
        }
        .液态玻璃醒目按钮(in: Capsule())
        .tint(.blue)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(
            !store.isProductAvailable
                || store.isPurchasing
                || store.isRestoring
                || store.isLoadingProduct
        )
        .frame(maxWidth: PremiumMetrics.primaryButtonWidth)
    }

    private var purchasedBadge: some View {
        Label("已购买PaperVN Premium", systemImage: "checkmark.seal.fill")
            .font(.headline)
            .foregroundStyle(.green)
            .padding(.horizontal, 18)
            .frame(maxWidth: PremiumMetrics.primaryButtonWidth, minHeight: 52)
            .液态玻璃(.regular, in: Capsule())
            .accessibilityElement(children: .combine)
    }

    private func purchaseStatus(_ message: String) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: message)
                .multilineTextAlignment(.center)

            if !store.isProductAvailable,
               store.hasAttemptedProductLoad,
               !store.isLoadingProduct {
                Button {
                    Task { await store.reloadProduct() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 28, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("重试")
                .help("重试")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var purchaseFooter: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) {
                restoreButton
                policyLinks
            }

            VStack(spacing: 8) {
                restoreButton
                policyLinks
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var restoreButton: some View {
        Button {
            Task {
                _ = await store.restorePurchases()
            }
        } label: {
            HStack(spacing: 5) {
                if store.isRestoring {
                    ProgressView()
                        .controlSize(.mini)
                }

                Text(restoreButtonTitle)
                    .lineLimit(1)
            }
            .frame(minHeight: 22)
        }
        .buttonStyle(.plain)
        .disabled(store.isRestoring || store.isPurchasing)
    }

    private var policyLinks: some View {
        HStack(spacing: 18) {
            Link("隐私政策", destination: Self.privacyPolicyURL)
                .lineLimit(1)
            Link("服务条款", destination: Self.termsOfServiceURL)
                .lineLimit(1)
        }
    }

    private var purchaseButtonTitle: LocalizedStringKey {
        if store.isLoadingProduct {
            return "正在连接App Store…"
        }
        if store.isPurchasing {
            return "正在处理…"
        }
        if store.isProductAvailable {
            return "支持PaperVN"
        }
        return "暂时无法购买"
    }

    private var restoreButtonTitle: LocalizedStringKey {
        store.isRestoring ? "正在恢复…" : "恢复购买"
    }

    private var purchaseDisplayPrice: String? {
        guard !store.isLoadingProduct, !store.isPurchasing else { return nil }
        return store.displayPrice
    }

    private var purchaseStatusMessage: String? {
        store.productLoadError ?? store.statusMessage
    }

    private func revealContent() {
        guard !hasAppeared else { return }
        if reduceMotion {
            hasAppeared = true
        } else {
            withAnimation(.spring(response: 0.72, dampingFraction: 0.78)) {
                hasAppeared = true
            }
        }
    }

    private func revealAnimation(delay: Double) -> Animation? {
        guard !reduceMotion else { return nil }
        return .smooth(duration: 0.62)
            .delay(delay)
    }

    private func focusAnimation(delay: Double) -> Animation? {
        guard !reduceMotion else { return nil }
        return .smooth(duration: 0.62)
            .delay(delay)
    }

    private static let privacyPolicyURL = URL(
        string: "https://papervn.jizpaper.com/PrivacyPolicy.html"
    )!
    private static let termsOfServiceURL = URL(
        string: "https://papervn.jizpaper.com/TermsOfService.html"
    )!
}

private struct PremiumMark: View {
    var body: some View {
        Image("PaperVNAppIcon")
            .resizable()
            .scaledToFit()
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}

private enum PremiumMetrics {
    static let contentWidth: CGFloat = 680
    static let purchaseBarWidth: CGFloat = 680
    static let primaryButtonWidth: CGFloat = 440
}

private enum PremiumPalette {
    static let action = Color.accentColor
}

#Preview("购买") {
    NavigationStack {
        PaperVNPremiumView()
    }
    .environmentObject(PaperVNPremiumStore(previewing: true))
}
