# Git Mobile OAuth setup

Last updated: 2026-11-23

Git Mobile uses GitLab's Authorization Code flow with PKCE. Authentication happens in
GitLab's web page, so username/password, 2FA, LDAP, SAML, and other
instance-configured sign-in methods remain between the user and GitLab. Git Mobile
never asks for or receives the user's password.

## Application settings

Use these values for every GitLab OAuth application:

| Setting | Value |
| --- | --- |
| Name | `Git Mobile` |
| Redirect URI | `git-mobile://oauth/callback` |
| Scope | `api` |
| Client type | Public/native (non-confidential) |
| PKCE method | `S256` |

The redirect URI must match exactly. If the GitLab version shows a
**Confidential** checkbox, leave it off. Git Mobile uses PKCE and does not accept,
store, or embed a client secret.

The `api` scope is required because the app reads data and completes
Todos. GitLab's `read_api` scope cannot perform that write operation.

## GitLab.com

Git Mobile's public GitLab.com Application ID is committed as the
`GITLAB_COM_OAUTH_APPLICATION_ID` user-defined build setting for both
Debug and Release. It identifies the registered public/native application; it
is not a credential. Do not add the corresponding client secret to the project
or app bundle.

Developers can temporarily override the Application ID for a local build:

```sh
xcodebuild \
  -project GitMobile.xcodeproj \
  -scheme GitMobile \
  GITLAB_COM_OAUTH_APPLICATION_ID=<application-id>
```

The value is expanded into the app's Info.plist at build time. An Xcode scheme
environment variable with the same name is also supported for local
development and takes precedence at runtime.

Live authorization, callback, user validation, and restored-session checks
pass with this registration on a physical iPhone. The client secret is not
required by or present in the app.

## Self-managed GitLab

A self-managed OAuth application belongs to that GitLab instance. A
GitLab.com Application ID cannot be reused on another host.

Choose the registration level allowed by the organization:

- A user can register a user-owned application under **Edit profile > Access >
  Applications** when the instance permits user-created applications.
- A group owner can register a group-owned application under the group's
  **Settings > Applications**.
- An administrator can register one instance-wide application under **Admin >
  Applications** and share its Application ID with users. GitLab's current
  administrator instructions recommend marking such an application trusted;
  trusted applications skip the per-user authorization prompt, so this should
  follow the organization's security policy.

Use the common application settings above. Copy only the Application ID into
Git Mobile's self-managed setup screen. The Application ID is saved as non-secret
configuration for that host; access and refresh tokens are saved in Keychain.

The MVP requires an HTTPS host whose certificate is trusted by iOS. HTTP,
custom certificate authorities, and client-certificate authentication are not
supported.

Live self-managed OAuth authorization, callback, and session checks also pass
with an instance-specific public Application ID supplied through this setup.

## GitHub sign-in (GitHub App, user access tokens)

Git Mobile signs into GitHub through a personal GitHub App. GitHub permits a
custom URL scheme as the app's Redirect URI, and the app registration decides
which flows are available:

| Setting | Value | Why |
| --- | --- | --- |
| Redirect URI | `git-mobile://oauth/callback` | Same callback as GitLab; the scheme is registered in the app bundle |
| Expire user authorization tokens | **On** | Provides `refresh_token` (8-hour access token, 6-month refresh, rotating) |
| Enable Device Flow | **On** | Fallback sign-in that needs no client secret (also the path for GitHub Enterprise) |
| Request user authorization (OAuth) during installation | Off | Sign-in does not go through the installation page |
| Allow wildcard matching | Off | Unused; one exact URI is registered |
| Webhook Active | Off | The app does not receive events |

Permissions (read-only horizon): **Metadata, Contents, Pull requests, Issues,
Actions → Read-only**, plus **Account → Email addresses → Read-only** for the
profile email. Everything else the profile screen shows (bio, company,
location, blog, social accounts, member since) is public data.

### Configuration values

GitHub sign-in reads three values, all resolved at build time via
`Configuration/Secrets.xcconfig` (git-ignored; copy
`Configuration/Secrets.xcconfig.example` to fill in):

| Key | Source | Secret? |
| --- | --- | --- |
| `GITHUB_COM_OAUTH_CLIENT_ID` | GitHub App settings → General → About → Client ID | no |
| `GITHUB_COM_OAUTH_CLIENT_SECRET` | GitHub App settings → General → **Client secrets** (`/settings/apps/<app>/client_secrets`, shown once) | **yes — never commit** |
| `GITLAB_COM_OAUTH_APPLICATION_ID` | GitLab OAuth application (this guide, above) | no |

The web flow (Authorization Code + PKCE, one Authorize tap, no code typing)
requires the client secret for the token exchange, so it is available when
`GITHUB_COM_OAUTH_CLIENT_SECRET` is set; without it the GitHub pill falls back
to the Device Flow, which only needs the Client ID.

Regenerating the client secret invalidates the previous one immediately; an
already-signed-in session keeps working because refresh requests do not use
the secret, and new sign-ins switch to the new secret after the next build.

## Troubleshooting

- **Unknown Application ID:** confirm that the ID came from the selected GitLab
  host, not GitLab.com or a different self-managed instance.
- **GitHub web flow unavailable:** the client secret is missing from
  `Configuration/Secrets.xcconfig`; the app falls back to Device Flow.
- **GitHub `incorrect_client_credentials`:** the stored client secret does not
  match the registered App (usually after regeneration); paste the new secret
  and rebuild.
- **Redirect URI mismatch:** set the registered URI to
  `git-mobile://oauth/callback`, including the lowercase scheme and path.
- **Application registration unavailable:** ask a group owner or administrator
  to register a shared application, or use Git Mobile's personal access token
  fallback.
- **Authorization denied or cancelled:** start sign-in again and approve the
  requested `api` scope.
- **Refresh rejected:** the grant may have expired or been revoked; sign in
  again.
- **Instance unreachable:** verify the HTTPS URL, network/VPN access, and
  certificate trust in Safari before retrying.

## Security boundaries

- Access tokens and refresh tokens are stored only in Keychain.
- OAuth Application/Client IDs are non-secret and may be committed.
- GitLab client secrets are never used by the iOS app (GitLab sign-in is
  public/native PKCE).
- The GitHub App client secret is the only secret in the build: it lives in
  the git-ignored `Configuration/Secrets.xcconfig`, never in source files,
  committed `.env` files, logs, fixtures, screenshots, analytics, or
  documentation.

See GitLab's official [OAuth API documentation][oauth] for the PKCE exchange
and refresh contract, [OAuth provider documentation][provider] for
application registration and ownership options, and GitHub's
[user access token documentation][gh-uat] for the GitHub App authorization
and refresh contract.

[oauth]: https://docs.gitlab.com/api/oauth2/
[provider]: https://docs.gitlab.com/integration/oauth_provider/
[gh-uat]: https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/authenticating-with-a-github-app-on-behalf-of-a-user
