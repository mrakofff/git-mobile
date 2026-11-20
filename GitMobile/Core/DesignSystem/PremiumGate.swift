import SwiftUI
import StoreKit

/// Gates content behind the paid tier: renders `content` when the
/// entitlement covers the requirement, otherwise a compact locked
/// pill that opens the paywall sheet. The sheet is Apple 3.1.2
/// complete — live price, auto-renew disclosure, restore, and the
/// Terms/Privacy links.
struct PremiumGate<Content: View>: View {
    let requirement: AppFeatureRequirement
    let lockedTitle: String
    @ViewBuilder let content: () -> Content

    @Environment(\.entitlementProvider)
    private var entitlementProvider
    @State private var showsPaywall = false

    var body: some View {
        if entitlementProvider.tier.unlocks(requirement) {
            content()
        } else {
            Button {
                showsPaywall = true
            } label: {
                LockedPill(title: lockedTitle)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("premium.gate")
            .sheet(isPresented: $showsPaywall) {
                PaywallView(featureTitle: lockedTitle)
                    .presentationDragIndicator(.visible)
            }
        }
    }
}

private struct LockedPill: View {
    let title: String

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: "lock.fill")
        }
        .font(.appFootnote.weight(.semibold))
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .foregroundStyle(.primary)
    }
}

/// The 3.1.2 paywall skeleton. Non-functional without a configured
/// product ID — the buy row only appears when the product loads, so
/// an unconfigured build shows the disclosure and links only.
struct PaywallView: View {
    let featureTitle: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.entitlementProvider)
    private var entitlementProvider
    @State private var product: Product?
    @State private var purchaseError: String?
    @State private var isPurchasing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headline
                    productSection
                    disclosures
                    legalLinks
                }
                .padding(.horizontal, 20)
            }
            .navigationTitle(featureTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert(
                "Purchase Failed",
                isPresented: purchaseErrorIsPresented
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(purchaseError ?? "")
            }
            .task(id: entitlementProvider.tier) {
                await loadProduct()
                await refreshEntitlement()
            }
        }
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(GitLabAppBranding.appName) Pro")
                .font(.appTitle2.bold())
            Text(
                "Unlock advanced features and support ongoing "
                    + "development."
            )
            .font(.appSubheadline)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var productSection: some View {
        if entitlementProvider.tier == .pro {
            Label(
                "You're subscribed. Thanks for supporting "
                    + "\(GitLabAppBranding.appName)!",
                systemImage: "checkmark.seal.fill"
            )
            .font(.appSubheadline)
            .foregroundStyle(Color.accentColor)
        } else if let product {
            Button {
                purchase(product)
            } label: {
                VStack(spacing: 2) {
                    Text(product.displayName)
                        .font(.appHeadline)
                    Text(
                        product.displayPrice + " / "
                            + subscriptionPeriodTitle(
                                product.subscription?
                                    .subscriptionPeriod
                            )
                    )
                    .font(.appFootnote)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .disabled(isPurchasing)

            Button("Restore Purchases") {
                Task {
                    try? await AppStore.sync()
                    await refreshEntitlement()
                }
            }
            .font(.appFootnote)
            .frame(maxWidth: .infinity)
        }
    }

    private var disclosures: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(
                "Payment is charged to your Apple ID at purchase "
                    + "confirmation. The subscription renews "
                    + "automatically unless cancelled at least 24 "
                    + "hours before the end of the current period; "
                    + "manage or cancel in App Store settings."
            )
            .font(.appFootnote)
            .foregroundStyle(.tertiary)
        }
    }

    private var legalLinks: some View {
        VStack(alignment: .leading, spacing: 4) {
            Link(
                "Terms of Use",
                destination: GitLabAppBranding.termsOfUseURL
            )
            Link(
                "Privacy Policy",
                destination: GitLabAppBranding.privacyPolicyURL
            )
        }
        .font(.appFootnote)
    }

    private var purchaseErrorIsPresented: Binding<Bool> {
        Binding {
            purchaseError != nil
        } set: { isPresented in
            if !isPresented {
                purchaseError = nil
            }
        }
    }

    private func loadProduct() async {
        product = nil
        guard
            let productID = LocalEntitlementProvider
                .configuredProductID()
        else {
            return
        }
        do {
            product = try await Product.products(for: [productID])
                .first
        } catch {
            // StoreKit unavailable (no ASC setup, offline) — the
            // paywall simply has no buy row.
            product = nil
        }
    }

    private func refreshEntitlement() async {
        guard
            let provider = entitlementProvider
                as? LocalEntitlementProvider
        else {
            return
        }
        await provider.refresh()
    }

    private func purchase(_ product: Product) {
        guard !isPurchasing else { return }
        isPurchasing = true
        Task {
            defer { isPurchasing = false }
            do {
                let result = try await product.purchase()
                switch result {
                case .success:
                    await refreshEntitlement()
                case .userCancelled, .pending:
                    break
                @unknown default:
                    break
                }
            } catch {
                purchaseError = error
                    .localizedDescription
            }
        }
    }

    private func subscriptionPeriodTitle(
        _ period: Product.SubscriptionPeriod?
    ) -> String {
        guard let period else { return "period" }
        let unit: String
        switch period.unit {
        case .day:
            unit = period.value == 1 ? "day" : "days"
        case .week:
            unit = period.value == 1 ? "week" : "weeks"
        case .month:
            unit = period.value == 1 ? "month" : "months"
        case .year:
            unit = period.value == 1 ? "year" : "years"
        @unknown default:
            unit = "period"
        }
        return period.value == 1 ? unit : "\(period.value) \(unit)"
    }
}
