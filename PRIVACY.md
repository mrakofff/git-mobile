# Git Mobile Privacy Policy

Effective date: July 27, 2026

Git Mobile is an unofficial, open-source iPhone client for GitLab. This policy
describes how the Git Mobile app handles information.

## Data Git Mobile handles

Git Mobile connects directly from your device to the GitLab instance you choose. It
requests the account and work data needed to provide the app's features, such
as your profile, projects, issues, merge requests, and Todos. This information
is shown to you in the app.

OAuth access and refresh tokens or a personal access token are stored in the
device-bound iOS Keychain. Git Mobile never receives your GitLab password, 2FA code,
or SSO credentials because GitLab handles web authentication.

## Collection and tracking

The Git Mobile project does not operate an application server and does not collect
your GitLab data, credentials, diagnostics, usage data, or identifiers. The app
contains no advertising, analytics, telemetry, or tracking SDKs and does not
track you across apps or websites.

## Purchases

If you subscribe to a paid tier, the purchase and its payment are handled
entirely by Apple through the App Store. Git Mobile checks the subscription
status on your device through Apple's StoreKit service and never receives or
displays your identity, address, or payment details, and the project does not
operate any server for entitlement checks. Subscription cancellations and
refunds are managed through your Apple ID settings and Apple support.

## Services you choose to contact

- Your selected GitLab instance receives API and OAuth requests needed to
  provide Git Mobile's features. That instance's operator controls its own data
  practices and privacy policy.
- Avatar images and links opened outside Git Mobile are requested from their
  displayed destination through iOS. Credentials are never added to those
  requests.
- Apple provides the operating system, Keychain, networking, App Store, and
  StoreKit services used by the app. Apple's own policies apply to those
  services.

Git Mobile does not sell or share personal data with the project maintainer or
advertising companies.

## Storage, retention, and deletion

Git Mobile keeps credentials in Keychain until you sign out or remove the app's data.
Signing out removes the stored GitLab session and credentials. Non-secret
self-managed OAuth application configuration may remain as an app preference
until it is replaced or the app is deleted.

Git Mobile keeps a bounded, account-scoped cache of GitLab API responses and avatar
images in the app's cache directory to improve startup and offline behavior.
iOS may remove this cache when space is needed, and Git Mobile removes an account's
cached data when you sign out of that account. Deleting Git Mobile removes its app
container; you can separately revoke an OAuth grant or personal access token
from your GitLab account.

If you enable new Todo alerts, iOS may periodically let Git Mobile contact your
GitLab instance directly in the background. Git Mobile stores the per-account opt-in,
an opaque account key, and previously observed Todo IDs in its local app
container so old Todos are not reported as new. Alert text is generic and is
scheduled locally through iOS; no Git Mobile-operated server or Apple Push
Notification service receives your GitLab credentials or Todo content.

Git Mobile cannot delete information held by a GitLab instance because the project
does not control that service. Use the account and privacy controls supplied
by your GitLab administrator or GitLab.com for server-side access, correction,
export, and deletion requests.

## Optional update relay (Live Activities)

If you use pipeline Live Activities and enable background updates, Git Mobile
registers the tracked pipeline with an update relay operated as part of this
open-source project. The relay receives and stores: a random per-install
identifier and a hash of its paired secret, the pipeline's or device's Apple
Push Notification service tokens (opaque to Git Mobile, no content), the
public identifiers needed to match webhook events (provider, project and
pipeline IDs or repository and run IDs), the static activity fields shown on
the card (project path, branch, pipeline number, URL), and the public job
states the Git host posts. On iOS 17.2+ it also stores the device's
push-to-start token and your standing pipeline subscriptions (provider,
project, optional branch) so a new pipeline can start a card without opening
the app. No Git credential, password or private data is ever sent to or stored
on the relay. Stored entries are deleted at the final activity update, when
you unregister or remove the subscriptions, when a push token becomes dead,
or after 24 hours (7 days for the push-to-start registration).

## Changes and questions

Material changes to this policy will be published in this repository with an
updated effective date. For questions or privacy concerns, open an issue in
the [Git Mobile repository](https://github.com/mrakofff/git-mobile/issues).
