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

### ios release

```sh
[bundle exec] fastlane ios release
```

Build the Flutter iOS app, upload metadata/screenshots/binary, then submit for review

### ios metadata_only

```sh
[bundle exec] fastlane ios metadata_only
```

Upload metadata and screenshots only

### ios submit_existing

```sh
[bundle exec] fastlane ios submit_existing
```

Submit the latest uploaded build for review without uploading assets again

----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
