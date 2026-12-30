# mobile-ci

Shared GitHub Actions workflows for React Native apps. This repo is public so
apps in any organization can call it. It must never hold secrets or app code.

| Workflow | What it does |
|---|---|
| `check.yml` | Lint, typecheck, test. Reads no secrets. |
| `plan-release.yml` | Decides what a merge, pull request or tag releases |
| `android-release.yml` | Builds with the app's Fastlane lane and uploads to Google Play or Firebase App Distribution |
| `ios-release.yml` | Builds with the app's Fastlane lane and uploads to App Store Connect |

## Guides (Indonesian)

- [Alur kerja dan rilis](docs/alur-rilis.md): for developers, QA and release owners
- [Memasang pipeline di app baru](docs/pasang-di-app.md): step-by-step setup

## Add it to an app

1. Copy `examples/ci.yml` and `examples/release.yml` to `.github/workflows/`.
2. Set `lane` to lanes that exist in the app's Fastfile.
3. Tell Android where the signing values go:
   - `build.gradle` reads variables such as `MYAPP_UPLOAD_STORE_FILE`: set `signing-prefix: MYAPP_UPLOAD`.
   - `build.gradle` reads a fixed file such as `keystore.jks`: set `keystore-path: android/app/keystore.jks`.
4. Add the secrets below to the app repo.
5. Optional: set `architectures: arm64-v8a` for faster testing builds. First make
   `abiFilters` in `build.gradle` read `reactNativeArchitectures`, or the app will
   claim CPU types it has no native code for. Never promote such a build to production.
6. Run a testing build from the Actions tab before the first production release.

## Secrets

Secrets live in each app repo, with the same names everywhere.

| Secret | How to fill it |
|---|---|
| `APP_ENV` | `gh secret set APP_ENV < .env` |
| `ANDROID_KEYSTORE_BASE64` | `base64 -i upload.jks \| gh secret set ANDROID_KEYSTORE_BASE64` |
| `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | `gh secret set NAME` |
| `PLAY_CONSOLE_JSON_BASE64` | Base64 of the Google Play service account JSON |
| `FIREBASE_SERVICE_ACCOUNT_BASE64` | Base64 of a service account JSON with the Firebase App Distribution Admin role. Only for `destination: firebase` |
| `IOS_CERTIFICATES_P12_BASE64`, `IOS_CERTIFICATES_PASSWORD` | Keychain Access: export the Apple Distribution certificate (and Apple Development for automatic signing) with its private key as one `.p12` |
| `APP_STORE_CONNECT_KEY_BASE64`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID` | App Store Connect API key (`.p8`) |

`APP_ENV` is optional for apps without a `.env.example`. When that file exists,
every key in it must have a value.

## What releases what

| Event | Result |
|---|---|
| Merge to the staging branch | Firebase App Distribution |
| Pull request to the production branch | Google Play internal testing |
| That pull request merged, `versionName` went up | Google Play production |
| Direct push to the production branch, or same `versionName` | Nothing |

The app workflow needs `pull-requests: read`. Agree on who may merge to the
production branch: on GitHub Free a private repo cannot enforce it.

## Versions

With `auto-version-code: true` the build uses the next free `versionCode` on
Google Play, so nobody has to raise it. Raise
`versionName` in `build.gradle` to release to production.

## Speed

- `android-release.yml` caches Gradle downloads and compiled libraries. Other
  branches read the cache written by builds on the default branch.
- Before the build starts it checks that Google accepts the Play key and that
  `versionCode` was not uploaded before.

## Safety

- Anyone who can push a branch to an app repo can read that repo's secrets with
  a workflow of their own. Keep write access small and require 2FA.
- Anyone who can change this repo can reach the secrets of every app that calls
  it. Call a fixed version (`@v1.4.0`), never `@main`.
- Release tags only work for commits that are already on the default branch.
- Third-party actions are pinned to a commit.

## Change it

Open a pull request. `self-test.yml` lints the workflows and runs the release
plan, tag, `.env` and credential steps. After merging, publish a new version tag, then update the
version in each app. Never move an existing tag.
