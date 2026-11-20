fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

## iOS

### ios bump

```sh
[bundle exec] fastlane ios bump
```

Bump version numbers in the Xcode project

### ios release_copy

```sh
[bundle exec] fastlane ios release_copy
```

Bump version numbers and prepare the release commit

### ios beta

```sh
[bundle exec] fastlane ios beta
```

Upload a TestFlight build

----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
