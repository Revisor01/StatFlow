import Foundation
import os
import StoreKit
import SwiftUI

@MainActor
class SupportManager: ObservableObject {
    static let shared = SupportManager()

    @Published var products: [Product] = []
    @Published var isLoading = false
    @Published var purchaseError: String?
    @Published var showThankYou = false

    /// A rating or tip request waiting for a calm moment.
    @Published var pendingAsk: FeedbackAsks.Ask?

    private var feedback = FeedbackAsks.load(from: .standard)
    private var launchCounted = false

    // Product IDs aus App Store Connect
    private let productIds = [
        "de.godsapp.statflow.support.small",   // 1,99€ — Kleiner Dank
        "de.godsapp.statflow.support.medium",  // 3,99€ — Großer Dank
        "de.godsapp.statflow.support.large"    // 5,99€ — Riesen Dank
    ]

    private init() {}

    func loadProducts() async {
        isLoading = true
        defer { isLoading = false }

        do {
            products = try await Product.products(for: productIds)
                .sorted { $0.price < $1.price }
        } catch {
            Logger.ui.error("Failed to load products: \(error.localizedDescription)")
        }
    }

    func purchase(_ product: Product) async {
        do {
            let result = try await product.purchase()

            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    feedback.supported()
                    feedback.save(to: .standard)
                    showThankYou = true
                case .unverified:
                    purchaseError = String(localized: "support.error.unverified", defaultValue: "Purchase could not be verified")
                }
            case .userCancelled:
                break
            case .pending:
                purchaseError = String(localized: "support.error.pending", defaultValue: "Purchase is being processed")
            @unknown default:
                break
            }
        } catch {
            purchaseError = error.localizedDescription
        }
    }

    // MARK: - Rating and Tip Requests

    /// Counted once per launch, not again when the root view reappears.
    func appLaunched() {
        guard !launchCounted else { return }
        launchCounted = true
        appOpened()
    }

    /// Counts a return from the background.
    func appOpened() {
        feedback.opened()
        feedback.save(to: .standard)
        guard pendingAsk == nil else { return }
        pendingAsk = feedback.due
    }

    /// Records that the waiting request was made.
    func asked(_ ask: FeedbackAsks.Ask) {
        feedback.asked(ask)
        feedback.save(to: .standard)
        pendingAsk = nil
    }
}

// MARK: - Support Product Extensions

extension Product {
    var symbolName: String {
        switch id {
        case "de.godsapp.statflow.support.small": return "cup.and.saucer.fill"
        case "de.godsapp.statflow.support.medium": return "gift.fill"
        case "de.godsapp.statflow.support.large": return "sparkles"
        default: return "heart.fill"
        }
    }

    var tierColor: Color {
        switch id {
        case "de.godsapp.statflow.support.small": return .blue
        case "de.godsapp.statflow.support.medium": return .purple
        case "de.godsapp.statflow.support.large": return .orange
        default: return .accentColor
        }
    }

    var supportName: String {
        switch id {
        case "de.godsapp.statflow.support.small":
            return String(localized: "support.small")
        case "de.godsapp.statflow.support.medium":
            return String(localized: "support.medium")
        case "de.godsapp.statflow.support.large":
            return String(localized: "support.large")
        default:
            return displayName
        }
    }
}
