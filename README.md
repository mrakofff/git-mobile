# Git Mobile

Git Mobile is an unofficial, native iPhone client for GitLab, built with
SwiftUI. Forked from [Glab for iOS](https://github.com/smolcars/glab-ios)
(MIT).

GITLAB is a trademark of GitLab Inc. GITHUB is a trademark of GitHub, Inc.
Git Mobile is not affiliated with, endorsed by, sponsored by, or approved by
GitLab Inc. or GitHub, Inc.

## Features

- GitLab.com and self-managed GitLab support
- GitHub (read-only preview) and self-managed GitHub Enterprise
- OAuth and personal access token sign-in
- Projects, issues, merge requests, commits, and pipelines
- Todos, search, discussions, mentions, and reactions
- Credentials stored securely in the iOS Keychain
- Dynamic Type and VoiceOver support

## Requirements

- iOS 26 or newer
- GitLab.com or GitLab 15.5 or newer
- Xcode with the iOS 26 SDK to build locally

## Build locally

Open `GitMobile.xcodeproj`, select the `GitMobile` scheme and an iPhone Simulator, then
run the app.

```sh
xcodebuild \
  -project GitMobile.xcodeproj \
  -scheme GitMobile \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  build
```

For self-managed OAuth configuration, see the
[OAuth setup guide](docs/OAUTH_SETUP.md).

## Privacy

Git Mobile does not collect analytics or tracking data. See the
[privacy policy](PRIVACY.md) for details.

## License

[MIT](LICENSE)
