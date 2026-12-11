import Combine
import Foundation
import OSLog
import StoreKit
import SwiftUI

extension Notification.Name {
    static let paperVNLibraryDidChange = Notification.Name(
        "PaperVN.libraryDidChange"
    )
}

@MainActor
final class PaperVNPremiumStore: ObservableObject {
    static let productID = "PaperVN_Premium"

    private static let logger = Logger(
        subsystem: "com.jizpaper.PaperVN",
        category: "StoreKit"
    )

    @Published private(set) var product: Product?
    @Published private(set) var isPurchased = false
    @Published private(set) var isLoadingProduct = false
    @Published private(set) var isPurchasing = false
    @Published private(set) var isRestoring = false
    @Published private(set) var isEntitlementResolved = false
    @Published private(set) var hasAttemptedProductLoad = false
    @Published private(set) var productLoadError: String?
    @Published var errorMessage: String?
    @Published private(set) var statusMessage: String?

    private let isPreviewing: Bool
    private let previewDisplayPrice: String?

    private var transactionUpdatesTask: Task<Void, Never>?

    var isProductAvailable: Bool {
        product != nil || previewDisplayPrice != nil
    }

    var displayPrice: String? {
        previewDisplayPrice ?? product?.displayPrice
    }

    init(previewing: Bool = false) {
        let isRunningForPreviews = ProcessInfo.processInfo.environment[
            "XCODE_RUNNING_FOR_PREVIEWS"
        ] == "1"
        isPreviewing = previewing || isRunningForPreviews
        previewDisplayPrice = isPreviewing ? "¥18.00" : nil

        guard !isPreviewing else {
            isEntitlementResolved = true
            hasAttemptedProductLoad = true
            return
        }

        transactionUpdatesTask = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard let self else { return }
                await self.handleTransaction(result)
            }
        }

        Task { await loadProduct() }
        Task { await refreshEntitlement() }
    }

    deinit {
        transactionUpdatesTask?.cancel()
    }

    func loadProductIfNeeded() async {
        guard product == nil else { return }

        if isLoadingProduct {
            while isLoadingProduct {
                do {
                    try await Task.sleep(for: .milliseconds(50))
                } catch {
                    return
                }
            }
            guard product == nil else { return }
        }

        await loadProduct()
    }

    func reloadProduct() async {
        await loadProduct()
    }

    func refreshForActiveScene() async {
        guard !isPreviewing else { return }
        await refreshEntitlement()
        guard product == nil else { return }
        await loadProduct()
    }

    @discardableResult
    func purchase() async -> Bool {
        guard !isPurchasing, !isRestoring else { return false }

        if isPreviewing {
            isPurchasing = true
            defer { isPurchasing = false }
            try? await Task.sleep(for: .milliseconds(450))
            isPurchased = true
            isEntitlementResolved = true
            return true
        }

        guard let product else {
            errorMessage = productLoadError ?? String(
                localized: "App Store商品暂时不可用，请稍后再试。"
            )
            return false
        }

        isPurchasing = true
        statusMessage = nil
        defer { isPurchasing = false }

        do {
            switch try await product.purchase() {
            case .success(let verificationResult):
                let transaction = try verified(verificationResult)
                guard transaction.productID == Self.productID else {
                    throw StoreError.unexpectedProduct
                }
                isPurchased = transaction.revocationDate == nil
                isEntitlementResolved = true
                await transaction.finish()
                return isPurchased

            case .userCancelled:
                return false

            case .pending:
                statusMessage = String(localized: "购买正在等待App Store处理。")
                return false

            @unknown default:
                throw StoreError.purchaseFailed
            }
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func restorePurchases() async -> Bool {
        guard !isRestoring, !isPurchasing else { return false }
        isRestoring = true
        statusMessage = nil
        defer { isRestoring = false }

        if isPreviewing {
            try? await Task.sleep(for: .milliseconds(450))
            isPurchased = true
            isEntitlementResolved = true
            return true
        }

        do {
            try await AppStore.sync()
            await refreshEntitlement()
            guard isPurchased else {
                statusMessage = String(localized: "没有找到PaperVN Premium的购买记录。")
                return false
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func clearError() {
        errorMessage = nil
    }

    private func loadProduct(maxAttempts: Int = 3) async {
        guard !isLoadingProduct else { return }
        isLoadingProduct = true
        hasAttemptedProductLoad = true
        productLoadError = nil
        statusMessage = nil
        defer { isLoadingProduct = false }

        var finalErrorMessage = String(
            localized: "App Store商品暂时不可用，请稍后再试。"
        )

        for attempt in 1...maxAttempts {
            do {
                let products = try await Product.products(for: [Self.productID])
                if let loadedProduct = products.first(where: {
                    $0.id == Self.productID
                }) {
                    product = loadedProduct
                    productLoadError = nil
                    return
                }

                finalErrorMessage = String(
                    localized: "App Store商品暂时不可用，请稍后再试。"
                )
                Self.logger.error(
                    "Product request attempt \(attempt, privacy: .public) returned no item for ID \(Self.productID, privacy: .public)"
                )
            } catch is CancellationError {
                return
            } catch {
                finalErrorMessage = String(
                    localized: "无法连接App Store，请检查网络后再试。"
                )
                Self.logger.error(
                    "Product request attempt \(attempt, privacy: .public) failed for ID \(Self.productID, privacy: .public): \(error.localizedDescription, privacy: .public)"
                )
            }

            guard attempt < maxAttempts else { break }
            do {
                try await Task.sleep(for: .milliseconds(700 * attempt))
            } catch {
                return
            }
        }

        product = nil
        productLoadError = finalErrorMessage
    }

    private func refreshEntitlement() async {
        var ownsPremium = false

        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.productID == Self.productID else {
                continue
            }
            if transaction.revocationDate == nil {
                ownsPremium = true
            }
        }

        isPurchased = ownsPremium
        isEntitlementResolved = true
    }

    private func handleTransaction(
        _ result: VerificationResult<StoreKit.Transaction>
    ) async {
        guard case .verified(let transaction) = result,
              transaction.productID == Self.productID else {
            return
        }

        isPurchased = transaction.revocationDate == nil
        isEntitlementResolved = true
        await transaction.finish()
    }

    private func verified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let value):
            return value
        case .unverified:
            throw StoreError.failedVerification
        }
    }

    private enum StoreError: LocalizedError {
        case failedVerification
        case purchaseFailed
        case unexpectedProduct

        var errorDescription: String? {
            switch self {
            case .failedVerification:
                return String(localized: "购买验证失败，请稍后再试。")
            case .purchaseFailed:
                return String(localized: "购买未完成，请稍后再试。")
            case .unexpectedProduct:
                return String(localized: "返回的商品与PaperVN Premium不匹配。")
            }
        }
    }
}
