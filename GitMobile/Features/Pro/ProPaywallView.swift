import StoreKit
import SwiftUI

/// Pro paywall: plans and prices come from StoreKit `Product`s, the
/// trial from the product's introductory offer, so nothing about price
/// or trial length is hardcoded here.
struct ProPaywallView: View {
    /// Adds a Done button when the paywall is presented as its own sheet.
    var isSheet = false

    @Environment(ProEntitlementStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPlan: ProPlan = .year
    @State private var showsManageSubscriptions = false
    /// Outside the Xcode IDE the simulators' storekitd never receives
    /// the local `.storekit` config, so products load forever; fall
    /// back to an explicit unavailable note instead of a spinner.
    @State private var hasWaitedForProducts = false

    // Apple's standard EULA covers auto-renewable subscriptions until
    // custom terms exist. TODO: replace with the app's own Terms URL.
    private static let termsURL = URL(
        string:
            "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"
    )!
    private static let privacyURL = GitLabAppBranding
        .repositoryURL
        .appending(path: "blob/master/PRIVACY.md")

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                hero
                featurePreviewStrip
                featuresCard

                if store.isProActive {
                    statusCard
                    if store.isOverrideActive {
                        overrideNote
                    }
                } else {
                    purchaseSection
                }

                footer
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Color.glabCanvas)
        .navigationTitle("Pro")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("pro.doneButton")
                }
            }
        }
        .manageSubscriptionsSheet(
            isPresented: $showsManageSubscriptions
        )
        .task {
            if store.productsState == .idle {
                await store.loadProducts()
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(10))
            hasWaitedForProducts = true
        }
    }

    private var planUnavailability: some View {
        VStack(spacing: 8) {
            Text("Plans are unavailable right now.")
                .font(.glabHeadline)
            Text(
                "Check your connection and App Store sign-in, then try again."
            )
            .font(.glabFootnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            Button("Try Again") {
                hasWaitedForProducts = false
                Task { await store.loadProducts() }
            }
            .buttonStyle(.glass)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Sections

    /// Value-first hero: the benefit, with the Pro mark shown as a
    /// gradient app-icon-style tile instead of a bare symbol.
    private var hero: some View {
        VStack(spacing: 10) {
            Image(systemName: "star.fill")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(
                    LinearGradient(
                        colors: [
                            Color.glabAccent,
                            Color.glabBrandWarm,
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: .rect(cornerRadius: 19, style: .continuous)
                )
                .accessibilityHidden(true)

            Text("\(GitLabAppBranding.appName) Pro")
                .font(.glabTitle.bold())
            Text("Your GitLab, everywhere.\nOn every account.")
                .font(.glabSubheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    /// Hero-feature preview: a miniature of what Pro actually adds —
    /// the home-screen widget tiles — so the value is seen, not read.
    private var featurePreviewStrip: some View {
        HStack(spacing: 10) {
            previewTile(
                "W",
                caption: "Pipelines",
                color: .green
            )
            previewTile(
                "3",
                caption: "Review",
                color: Color.glabAccent
            )
            previewTile(
                "12",
                caption: "Todos",
                color: .orange
            )
        }
        .frame(maxWidth: 280)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview of Pro widgets")
    }

    private func previewTile(
        _ value: String,
        caption: String,
        color: Color
    ) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.glabTitle3.bold())
            Text(caption)
                .font(.glabCaption2)
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity, minHeight: 64)
        .glassEffect(
            .regular.interactive(),
            in: .rect(cornerRadius: 12)
        )
    }

    private var featuresCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            feature("square.grid.2x2.fill", "Home & Lock Screen widgets")
            feature("bolt.horizontal.fill", "Pipeline status on your Lock Screen", color: .green)
            feature("wand.and.stars", "Siri, Shortcuts & Spotlight", color: .purple)
            feature("square.and.arrow.up.fill", "Create issues from anywhere", color: .orange)
            feature(
                "person.2.fill",
                "More than one account per provider", color: Color.glabAccent
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }

    private func feature(
        _ icon: String,
        _ title: String,
        color: Color = .gray
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.glabCallout)
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(
                    color,
                    in: .rect(cornerRadius: 7, style: .continuous)
                )
            Text(title).font(.glabCallout)
        }
    }

    private var statusCard: some View {
        Label {
            Text(statusText)
                .font(.glabCallout.weight(.semibold))
        } icon: {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(.green)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .accessibilityIdentifier("pro.status")
    }

    private var overrideNote: some View {
        Label(
            "Pro is on for this personal build.",
            systemImage: "hammer.fill"
        )
        .font(.glabFootnote)
        .foregroundStyle(.secondary)
        .accessibilityIdentifier("pro.overrideNote")
    }

    @ViewBuilder
    private var purchaseSection: some View {
        switch store.productsState {
        case .idle:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 80)
        case .loading:
            if hasWaitedForProducts {
                planUnavailability
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
        case let .failed:
            planUnavailability
        case .loaded:
            if store.products.isEmpty {
                planUnavailability
            } else {
                plansAndCallToAction
            }
        }
    }

    private var plansAndCallToAction: some View {
        VStack(spacing: 12) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    ForEach(ProPlan.allCases, id: \.self) { plan in
                        if let product = store.products[plan] {
                            planCard(plan, product)
                        }
                    }
                }
            }

            Button {
                Task { await store.purchase(selectedPlan) }
            } label: {
                HStack(spacing: 8) {
                    if store.purchaseState == .purchasing {
                        ProgressView()
                    }
                    Text(callToActionTitle)
                        .font(.glabHeadline)
                }
                .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(
                selectedProduct == nil
                    || store.purchaseState.isBusy
            )
            .accessibilityIdentifier("pro.subscribeButton")

            if let caption = priceCaption {
                Text(caption)
                    .font(.glabCaption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("pro.priceCaption")
            }

            purchaseMessage
        }
    }

    private func planCard(
        _ plan: ProPlan,
        _ product: Product
    ) -> some View {
        let isSelected = plan == selectedPlan
        return Button {
            selectedPlan = plan
        } label: {
            VStack(spacing: 3) {
                Text(plan.title)
                    .font(.glabSubheadline.weight(.semibold))
                Text(product.displayPrice)
                    .font(.glabTitle3.bold())
                Text(
                    "per "
                        + Self.periodName(
                            product.subscription?.subscriptionPeriod
                        )
                )
                .font(.glabCaption)
                .foregroundStyle(.secondary)
                if let badge = savingsBadge(for: plan) {
                    Text(badge)
                        .font(.glabCaption.weight(.semibold))
                        .foregroundStyle(Color.glabAccent)
                }
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 92)
            .padding(.vertical, 8)
            .glassEffect(
                isSelected
                    ? .regular.tint(Color.glabAccent.opacity(0.28))
                        .interactive()
                    : .regular.interactive(),
                in: .rect(cornerRadius: 16)
            )
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(
                            Color.glabAccent,
                            lineWidth: 2
                        )
                }
            }
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("pro.plan.\(plan.rawValue)")
    }

    @ViewBuilder
    private var purchaseMessage: some View {
        switch store.purchaseState {
        case .pending:
            Text("Waiting for approval.")
                .font(.glabFootnote)
                .foregroundStyle(.secondary)
        case let .failed(message):
            Text(message)
                .font(.glabFootnote)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("pro.error")
        default:
            EmptyView()
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            GlassEffectContainer(spacing: 0) {
                HStack(spacing: 0) {
                    Button {
                        Task { await store.restore() }
                    } label: {
                        Label(
                            "Restore",
                            systemImage: "arrow.clockwise"
                        )
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                    .disabled(store.purchaseState.isBusy)
                    .accessibilityIdentifier("pro.restoreButton")

                    Divider().frame(height: 18)

                    Button {
                        showsManageSubscriptions = true
                    } label: {
                        Label(
                            "Manage",
                            systemImage: "gearshape"
                        )
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                    .accessibilityIdentifier("pro.manageButton")
                }
                .font(.glabSubheadline)
                .glassEffect(.regular, in: .capsule)
            }

            HStack(spacing: 6) {
                Link("Terms", destination: Self.termsURL)
                Text("·").foregroundStyle(.tertiary)
                Link("Privacy", destination: Self.privacyURL)
            }
            .font(.glabCaption)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Derived text

    private var selectedProduct: Product? {
        store.products[selectedPlan]
    }

    private var trialOffer: Product.SubscriptionOffer? {
        guard
            store.isIntroOfferEligible,
            let offer = selectedProduct?.subscription?
                .introductoryOffer,
            offer.paymentMode == .freeTrial
        else {
            return nil
        }
        return offer
    }

    private var callToActionTitle: String {
        if let trialOffer {
            return "Try Free for "
                + Self.durationName(trialOffer.period)
        }
        return "Subscribe"
    }

    private var priceCaption: String? {
        guard let product = selectedProduct else { return nil }
        let price =
            "\(product.displayPrice) per "
            + Self.periodName(
                product.subscription?.subscriptionPeriod
            )
        if let trialOffer {
            return "\(Self.durationName(trialOffer.period)) free, "
                + "then \(price). Cancel anytime."
        }
        return "\(price). Cancel anytime."
    }

    private func savingsBadge(for plan: ProPlan) -> String? {
        guard
            plan == .year,
            let yearly = store.products[.year],
            let monthly = store.products[.month],
            monthly.price > 0
        else {
            return nil
        }
        let full = monthly.price * 12
        let saved = (full - yearly.price) / full * 100
        let percent = Int(
            NSDecimalNumber(decimal: saved).doubleValue.rounded()
        )
        return percent > 0 ? "Save \(percent)%" : nil
    }

    private var statusText: String {
        switch store.accessState {
        case let .active(expiresAt):
            if let expiresAt {
                return "Pro is active until "
                    + expiresAt.formatted(date: .abbreviated, time: .omitted)
                    + "."
            }
            return "Pro is active."
        case .gracePeriod:
            return "Payment issue. Pro stays on while Apple retries."
        default:
            return "Pro is active."
        }
    }

    /// "week" for a one-unit period, "2 weeks" otherwise.
    private static func periodName(
        _ period: Product.SubscriptionPeriod?
    ) -> String {
        guard let period else { return "period" }
        return period.value == 1
            ? unitName(period.unit)
            : durationName(period)
    }

    /// "1 week", "3 days" for an offer period.
    private static func durationName(
        _ period: Product.SubscriptionPeriod
    ) -> String {
        let unit = unitName(period.unit)
        return "\(period.value) \(unit)\(period.value == 1 ? "" : "s")"
    }

    private static func unitName(
        _ unit: Product.SubscriptionPeriod.Unit
    ) -> String {
        switch unit {
        case .day: "day"
        case .week: "week"
        case .month: "month"
        case .year: "year"
        @unknown default: "period"
        }
    }
}

extension ProPlan {
    fileprivate var title: String {
        switch self {
        case .month: "Monthly"
        case .year: "Yearly"
        }
    }
}
