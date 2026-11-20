# Git Mobile Monetization Plan

Status: foundation only — no products exist in App Store Connect yet.
The entitlement mechanism (`Core/Entitlements/`) and the paywall skeleton
(`Core/DesignSystem/PremiumGate.swift`) are in the app but inert until the
`SUBSCRIPTION_PRODUCT_ID` build setting is filled (it ships empty).

## What is already decided

- **License stays MIT.** The fork includes MIT code from Glab for iOS whose
  notice must be preserved; MIT also permits selling copies through the App
  Store. The App Store *license agreement for buyers* (Apple EULA or a custom
  EULA in the License Agreement field) is independent of the source license
  and does not conflict with it.
- **IAP only (3.1.1).** A subscription for app features must use Apple
  In-App Purchase; external purchase links are out of scope.
- **Privacy stays "Data Not Collected".** Entitlement checks are on-device
  via StoreKit 2 (`Transaction.currentEntitlements`); no server is operated,
  no purchase data reaches the developer. PRIVACY.md has a Purchases section.
- **Trademark notice is generated** from `ProviderManifest.trademarkHolder`
  (`Core/Providers/ProviderDisclaimer.swift`) — adding a provider extends it.

## Mechanism (dev side)

- `AppFeatureTier` (free / pro) + `AppFeatureRequirement` gate values.
- `EntitlementProviding` protocol; `LocalEntitlementProvider` reads StoreKit 2
  entitlements, `StaticEntitlementProvider` forces a tier for previews/tests.
- `PremiumGate(requirement:lockedTitle:content:)` renders gated content or a
  locked pill that opens `PaywallView` (3.1.2-complete: price, auto-renew
  disclosure, Restore, Terms/Privacy links).
- Product ID: build setting `SUBSCRIPTION_PRODUCT_ID` (present in both
  configs, empty by default) → Info.plist `SubscriptionProductID`;
  empty or unresolved = all free. Debug builds can also override it with the
  `SUBSCRIPTION_PRODUCT_ID` environment variable.

## Before launching the subscription (checklist)

1. Create a subscription group and product in ASC; put its product ID in the
   build settings of the release branch.
2. Custom EULA (optional, recommended): draft Terms of Use covering the
   subscription terms (billing period, auto-renewal, no refunds through the
   developer) and paste it into ASC → App Information → License Agreement
   (URL EULA). Update `GitLabAppBranding.termsOfUseURL` to match.
3. App Privacy section in ASC: keep "Data Not Collected" (StoreKit purchase
   data is collected by Apple, not by the app).
4. App Review notes: point the reviewer at what is gated and how to restore
   purchases; provide a demo account if any gated feature needs server state.
5. App Store description and screenshots must not imply features that are
   gated, and the description must disclose price/period/auto-renew for the
   subscription (3.1.2 also requires it on the paywall — implemented).

## Candidate features for the paid tier

To be decided when the roadmap stabilizes; keep the count small and pick
features that are self-contained (no half-gated screens):

- Multiple provider accounts beyond N (e.g. > 2).
- Extra Home dashboard presets / custom layout limits.
- Advanced appearance (app icon themes).
- Priority support not allowed (3.1.2 prohibits "support" as a benefit
  tied only to purchasable features — phrase marketing copy carefully).

Any gated feature must still work read-only or with a visible locked pill
via `PremiumGate` — never hide core unofficial-client parity features.
