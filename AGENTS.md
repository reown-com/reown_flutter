# AGENTS.md

This file provides guidance to AI agents when working with code in this repository.

## AI Skills

When writing or modifying Flutter/Dart code in this repository, use the **flutter-coding** skill located at:
- `.claude/skills/flutter-coding/SKILL.md` - Core patterns, validation checklist, and Flutter/Dart best practices

This skill encodes project-specific conventions including interface-based design, freezed models, event-driven architecture, code generation patterns, and testing practices aligned with official Flutter guidelines.

## Project Overview

**Reown Flutter** is a Flutter/Dart SDK implementing the WalletConnect protocol for multi-platform applications. Reown (formerly WalletConnect) is the communications protocol for web3, bringing the ecosystem together by enabling hundreds of wallets and apps to securely connect and interact.

### Key Information
- **Repository**: https://github.com/reown-com/reown_flutter
- **Published Packages**: https://pub.dev/publishers/reown.com/packages
- **Documentation**: 
  - AppKit: https://docs.reown.com/appkit/flutter/core/installation
  - WalletKit: https://docs.walletconnect.com/wallets/flutter/installation
- **License**: Apache 2.0

### Tech Stack
- **Dart**: 3.8.0+ with null safety
- **Flutter**: 1.10.0+ for cross-platform UI
- **Platforms**: Android, iOS, Web, macOS, Linux, Windows
- **Cryptography**: ed25519_edwards, x25519, pinenacl, crypto, pointycastle
- **Networking**: http, web_socket_channel, connectivity_plus
- **Storage**: flutter_secure_storage, shared_preferences
- **UI Components**: flutter_svg, cached_network_image, custom_sliding_segmented_control, shimmer
- **Blockchain**: web3dart, eth_sig_util_plus, bs58
- **Code Generation**: build_runner, freezed, json_serializable
- **Testing**: flutter_test, mockito, flutter_lints

### Multi-Chain Support
- EVM chains (Ethereum, Polygon, Arbitrum, Optimism, etc.)
- Solana
- Polkadot
- Kadena
- Tron
- Cosmos

## Repository Structure

This is a **monorepo** containing multiple Flutter packages organized in a layered architecture:

```
reown_flutter/
├── packages/
│   ├── reown_core/          # Foundation layer
│   ├── reown_sign/          # Sign protocol implementation
│   ├── reown_walletkit/     # Wallet-side implementation
│   ├── reown_appkit/        # Full-featured UI toolkit
│   ├── reown_yttrium/       # Chain abstraction layer (early access)
│   ├── reown_yttrium_utils/ # Yttrium utilities
│   ├── reown_cli/           # Command-line tool
│   ├── walletconnect_pay/   # Payment protocol
│   └── pos_client/          # Point of sale SDK
├── scripts/                 # Build and utility scripts
├── .github/                 # CI/CD workflows
└── assets/                  # Shared assets
```

### Package Dependencies

The packages follow a dependency hierarchy:

**Independent packages** (no internal reown dependencies):
- **reown_yttrium**: Chain abstraction layer (ERC-4337, ERC-7702 support)
- **walletconnect_pay**: Payment protocol implementation
- **reown_cli**: Command-line tool
- **pos_client**: Point of sale SDK

**Dependent chain**:

1. **reown_core** (Foundation)
   - Depends on: `reown_yttrium`
   - Provides: networking, cryptography, storage, message serialization

2. **reown_sign** (Protocol Layer)
   - Depends on: `reown_core`
   - Provides: Sign protocol implementation, session management

3. **reown_appkit** (DApp Side)
   - Depends on: `reown_core`, `reown_sign`
   - Provides: Full UI toolkit with modals, QR codes, WebView support

4. **reown_walletkit** (Wallet Side)
   - Depends on: `reown_core`, `reown_sign`, `walletconnect_pay`
   - Provides: Wallet-side WalletConnect functionality

Note: `reown_appkit` and `reown_walletkit` are independent of each other.

### Package Details

#### reown_core
Foundation layer with:
- Networking: WebSocket via `web_socket_channel`, HTTP client
- Cryptography: ed25519, x25519, pointycastle
- Secure storage: `flutter_secure_storage` with fallback to `shared_preferences`
- Connectivity detection: `connectivity_plus`
- MessagePack serialization: `msgpack_dart`
- Pairing and session management
- Expiration tracking

#### reown_sign
Sign protocol implementation:
- Uses `web3dart` for EVM chain interactions
- `freezed` for immutable models
- Session proposal, request, and approval handling
- Auth protocol support
- Namespace management

#### reown_walletkit
Wallet implementation:
- Orchestrates `reown_core` networking and `reown_sign` protocol
- Provides wallet-side WalletConnect functionality
- Key management and signing
- Multi-chain wallet support

#### reown_appkit
Full-featured UI toolkit:
- Third-party wallet connectors (Phantom, Solflare) and Magic email wallet
- WebView support for WalletConnect
- QR code generation (`qr_flutter_wc`)
- Comprehensive modal components
- Asset caching (`cached_network_image`)
- Shimmer loading effects

#### reown_yttrium
Chain abstraction layer (early access):
- Smart account functionality (ERC-4337, ERC-7702)
- Native platform plugins (Android/iOS)
- `freezed` for immutable models
- `eth_sig_util_plus` for signature utilities

#### walletconnect_pay
Payment protocol plugin:
- Crypto and stablecoin payment acceptance
- Multi-blockchain network support
- Native platform plugins (Android/iOS)
- `freezed` for immutable models

#### reown_cli
Command-line tool:
- Flutter project scaffolding with AppKit SDK integration
- Project generation and setup automation

#### pos_client
Point of Sale SDK:
- Cryptocurrency payment acceptance for POS systems
- QR code generation for payment requests
- Event-driven architecture
- Depends on `reown_core` and `reown_sign` at runtime

## Key Commands

### Setup and Generation

```bash
# Generate all packages (run from root)
sh scripts/generate_all.sh

# Generate a specific package
cd packages/reown_core
sh generate_files.sh

# Clean all packages
sh scripts/clean_all.sh
```

### Development

```bash
# Convert to local dependencies (for monorepo development)
sh scripts/convert_to_local_deps.sh

# Convert back to pub.dev dependencies
sh scripts/convert_to_pub_deps.sh

# Resolve dependencies for a specific package or example app
cd packages/reown_appkit/example/base
flutter pub get

# Run WalletKit example
cd packages/reown_walletkit/example
flutter run --dart-define="PROJECT_ID=0123..." --flavor internal

# Run AppKit example
cd packages/reown_appkit/example/base
flutter run --dart-define="PROJECT_ID=0123..." --flavor internal
```

### Testing

```bash
# Run tests for a specific package
cd packages/reown_core
flutter test

# Run all tests
flutter test --reporter expanded
```

### Code Quality

```bash
# Format code
dart format .

# Analyze code
flutter analyze

# Run linter
dart run flutter_lints
```

### Publishing

Packages are published via GitHub Actions workflow (`.github/workflows/publish-packages.yml`):

1. Manual trigger via `workflow_dispatch`
2. Select which packages to publish
3. Workflow handles:
   - Dependency version updates
   - Code generation
   - Publishing to pub.dev
   - Creating PR with updates

**Publishing Order** (due to dependencies):

Independent packages (run in parallel):
- `reown_yttrium`
- `walletconnect_pay`
- `reown_cli`
- `pos_client`

Dependent chain:
1. `reown_yttrium` → `reown_core` (core depends on yttrium)
2. `reown_core` → `reown_sign` (sign depends on core)
3. `reown_sign` → `reown_appkit` (appkit depends on core, sign)
4. `reown_sign` + `walletconnect_pay` → `reown_walletkit` (walletkit depends on core, sign, walletconnect_pay)

Note: `reown_appkit` and `reown_walletkit` are independent and can be published in parallel after `reown_sign`.

## Architecture Overview

### Layered Architecture

```
┌─────────────────────────────────────┐
│   reown_appkit (UI Toolkit)        │
│   reown_walletkit (Wallet)          │
└──────────────┬──────────────────────┘
               │
┌──────────────▼──────────────────────┐
│   reown_sign (Protocol)             │
└──────────────┬──────────────────────┘
               │
┌──────────────▼──────────────────────┐
│   reown_core (Foundation)            │
│   - Networking                       │
│   - Cryptography                     │
│   - Storage                          │
│   - Pairing                          │
└─────────────────────────────────────┘
```

### Core Components

#### Networking Layer
- **RelayClient**: WebSocket-based relay communication
- **HttpWrapper**: HTTP client for REST APIs
- **MessageTracker**: Tracks sent/received messages
- **HeartBeat**: Connection health monitoring

#### Cryptography
- **Crypto**: Key generation, encryption, signing
- **KeyChain**: Secure key storage
- **Pairing**: Secure pairing establishment

#### Storage
- **SecureStore**: Encrypted storage with `flutter_secure_storage`
- **SharedPrefsStores**: Fallback storage
- **GenericStore**: Type-safe storage abstraction

#### Protocol
- **SignClient**: Sign protocol client
- **SignEngine**: Protocol state machine
- **SessionStore**: Session persistence
- **Expirer**: Automatic expiration handling

### Design Patterns

- **Interface-based Design**: Public APIs defined via interfaces
- **Dependency Injection**: Constructor-based DI
- **Event-driven**: Uses `event` package for reactive programming
- **Immutable Models**: `freezed` for data classes
- **Code Generation**: `build_runner` for JSON serialization and freezed

## Development Notes

### Code Generation

Most packages use code generation:
- **Freezed**: Immutable data classes with union types
- **json_serializable**: JSON serialization/deserialization
- **build_runner**: Orchestrates code generation

**Important**: Always run `generate_files.sh` after modifying:
- Models with `@freezed` or `@JsonSerializable`
- Files importing generated code

### Dependency Management

**Local Development**:
- Packages use `path: ../package_name/` for internal dependencies
- Use `convert_to_local_deps.sh` to switch to local paths

**Publishing**:
- Packages use version constraints: `^1.2.3`
- Use `convert_to_pub_deps.sh` before publishing
- Publishing workflow automatically updates dependencies

### Version Management

- Each package has its own version in `pubspec.yaml`
- Follow semantic versioning (MAJOR.MINOR.PATCH)
- Breaking changes require major version bump
- Dependencies use caret constraints (`^`) for flexibility

### Testing Strategy

- **Unit Tests**: Test business logic in isolation
- **Widget Tests**: Test UI components
- **Integration Tests**: End-to-end flows (using Maestro)
- **Mocking**: Use `mockito` for dependencies

### Maestro E2E Pay Tests

WalletConnect Pay flows are tested with [Maestro](https://maestro.mobile.dev/) E2E tests. Test flows are **shared** across RN, Kotlin, and Flutter wallet samples and live in the [WalletConnect/actions](https://github.com/WalletConnect/actions) repo (not in this repo).

**Test ID convention**: Flutter widgets use `Semantics(identifier: 'test-id', label: 'test-id')` which maps to Android `resource-id` for Maestro's `id:` selector. Pay-specific IDs are prefixed with `pay-` (e.g. `pay-button-pay`, `pay-option-0`, `pay-result-success-icon`); `button-scan` is only used to detect that the home screen has rendered. Select-screen option rows additionally expose a stable, network+token-keyed id `pay-option-{assetSymbol}-{networkName}` (lowercased, spaces → `-`, e.g. `pay-option-usdt-polygon`) wrapping the index-based `pay-option-{index}`, so a flow can pick a specific asset+network when a token appears on multiple networks. The first-time token-setup note (e.g. the USDT Permit2 `approve` step) is exposed as `pay-loading-setup-note`.

**USDT-on-Polygon (Permit2) flow** (`pay_usdt_polygon`): USDT on Polygon is a plain ERC-20 (no EIP-3009/2612), so WC Pay uses the Permit2 path — the wallet sends an on-chain `approve` (allowance) tx **and then** the payment tx. (USDT on Arbitrum is EIP-3009 / signature-based, so it never needs an on-chain approve; Polygon is used precisely because it does.) To keep `approve` exercised on every run, CI resets the Permit2 allowance back to `0` after the suite via the shared `WalletConnect/actions/maestro/permit2-reset` action (a Node step that signs a tx — the private key goes via env, never the CLI). The test wallet must hold USDT **and** a little POL (gas) on Polygon.

**Payment link delivery**: Flows open each payment link as a deep link, `<DEEPLINK_PREFIX><encodeURIComponent(payment link)>`, via Maestro `openLink`. For the internal flavor the prefix is `wcflutterwallet-internal://wc?uri=` (passed with `--env DEEPLINK_PREFIX=...` in CI and by `run-maestro-pay-tests.sh`). `DeepLinkHandler` unwraps the `uri` payload and routes pay links to `IWalletKitService.pair` (the payment flow), not raw WalletConnect pairing.

**Test mode**: Build with `--dart-define="ENABLE_TEST_MODE=true"` and `--dart-define="TEST_WALLET_PRIVATE_KEY=<hex>"` to use a funded wallet.

**Running locally**:
1. `./scripts/setup-maestro-pay-tests.sh` — downloads test flows from WalletConnect/actions
2. Copy `.env.maestro.example` to `.env.maestro` with merchant secrets
3. Build APK with test mode + funded wallet private key
4. `APP_ID=com.walletconnect.flutterwallet.internal ./scripts/run-maestro-pay-tests.sh`

**CI**: `.github/workflows/ci_e2e_pay_tests.yml` runs Android (`ubuntu-16core`, emulator) and iOS (`macos-latest-xlarge`, simulator) lanes. It uses shared pay test flows and never uploads APK/IPA — only debug output.

**CI test wallets**: CI doesn't store a private key. `.github/actions/derive-e2e-wallet` derives each lane's account from the `TEST_WALLET_MNEMONIC` secret, which the other SDK repos share: `m/44'/60'/0'/0/5` for Android and `/6` for iOS. Each repo and lane has its own index, so no other run's Permit2 reset or `approve` nonce races with this suite. The job fails if the derived address doesn't match the `TEST_WALLET_ADDRESS_ANDROID` / `TEST_WALLET_ADDRESS_IOS` repo variable. Each lane runs in its own `e2e-wallet-flutter-<platform>` concurrency group, so runs from different refs queue instead of paying at the same time. `e2e_balance_check.yml` checks both addresses (Base USDC, Optimism USDC, Polygon USDT and POL), one at a time, in the `e2e-faucet-requests` concurrency group. To set or rotate the wallets (keep `--mnemonic-index` in sync with `index` in `ci_e2e_pay_tests.yml`):

```bash
gh secret set TEST_WALLET_MNEMONIC -R reown-com/reown_flutter < mnemonic.txt
gh variable set TEST_WALLET_ADDRESS_ANDROID -R reown-com/reown_flutter \
  --body "$(cast wallet address --mnemonic mnemonic.txt --mnemonic-index 5)"
gh variable set TEST_WALLET_ADDRESS_IOS -R reown-com/reown_flutter \
  --body "$(cast wallet address --mnemonic mnemonic.txt --mnemonic-index 6)"
```

A new address must be funded (Base USDC, Optimism USDC, Polygon USDT and POL, each token under $9.99 so `pay_insufficient_funds` stays unaffordable) and must submit Pay's compliance details form once, or the no-KYC flows fail.

**CI retry and iOS simulators**: Both lanes run `.github/scripts/maestro/maestro-suite.sh`. If any flow fails, it re-runs only the flows the JUnit report marks as failed, once (the full suite when there's no report; no retry after a cancel). Android runs it via `maestro-android.sh`, which installs and smoke-checks the APK and captures logcat. iOS creates `IOS_SIMULATORS` (2) fresh simulators from the newest iPhone device type, slims them with [simslim](https://github.com/MobAI-App/simslim) (`.github/scripts/maestro/boot-simulators.sh`, profile `simslim-ci.json`), and splits the suite across them with `--shard-split`. Sharding is nonce-safe because only `pay_usdt_polygon` sends txs. Maestro is pinned to 2.10.0. Debug artifacts always include recordings, JUnit reports and the Maestro console log (no `--debug-output`: its `commands-*.json` hold the WPAY values). The full Android logcat and the iOS app syslog are uploaded only when the job fails.

### Maestro E2E Connect Tests (WX SLO 2)

`.github/workflows/ci_e2e_connect_tests.yml` (jobs `E2E Connect - Android` / `E2E Connect - iOS`) runs the WalletKit connect suite: dApp → pairing → session proposal → wallet approves → session settled → `personal_sign`. The Flutter sample wallet (`packages/reown_walletkit/example`) and the Flutter AppKit sample dApp (`packages/reown_appkit/example/base`), both internal flavor, run on the same emulator/simulator. Android runs on PRs, nightly (03:00 UTC) and on dispatch; iOS nightly and on dispatch only. The wallet is unfunded (fresh account, no test mode): `personal_sign` needs no gas. Flows live in `.maestro/` (tag `connect`): `connect_approve_sign`, `connect_reject`, `sign_reject`, `connect_session_persists`. Names, tag, env and test ids match react-native-examples, reown-kotlin and reown-swift.

The goal is one set of YAML for every platform in `WalletConnect/actions`, so the flows are split in three:

- **Top-level flows** (`.maestro/connect_*.yaml`, `sign_reject.yaml`) have nothing platform-specific: every dApp check goes through a dApp-specific sub-flow, and the wallet's "Connected apps" check matches all samples' wording. They can move to `WalletConnect/actions` as they are.
- **Shared wallet-side sub-flows** (`flows/connect_launch_wallet`, `connect_wallet_request`, `connect_settle`, `connect_back_to_dapp`, `connect_ios_open_prompt`, `connect_dapp_id`) are byte-identical to react-native-examples' (and reown-swift's). Don't edit them here only; change them in all repos.
- **dApp-specific sub-flows** (the only files each repo keeps): `connect_launch_dapp`, `connect_open_dapp`, `connect_select_wallet` (taps the "Flutter Sample Wallet" custom wallet), `connect_send_sign`, `connect_disconnect_dapp`, `connect_dapp_connected` (session settled), `connect_dapp_rejected` (proposal rejected), `connect_dapp_sign_result` (env `SIGN_RESULT`: `success` / `failed`).

**Env**: `APP_ID` (wallet), `DAPP_APP_ID` (dApp), `DAPP_NAME` (regex for the dApp's metadata name, which the wallet's session rows show; `Reown's AppKit` here). `maestro-suite.sh` takes the tag from `MAESTRO_TAGS` and passes `DAPP_APP_ID` / `DAPP_NAME` only when set; `maestro-android.sh` also installs and smoke-checks `DAPP_APK_PATH` when `DAPP_APP_ID` is set.

**Ids the flows rely on**: wallet `button-scan` (header scan button), `wallet-request-approve` / `wallet-request-reject` (`CustomButton.testId`, ids in `lib/utils/test_ids.dart`; set on the session proposal, session authenticate, sign/send and Kadena request sheets); dApp `connect-button` (AppKit connect button while disconnected), `disconnect-button` and `sign-message-button` (`personal_sign`) in `pages/connect_page.dart`, plus the result dialog title `personal_sign success` / `personal_sign error` (`widgets/method_dialog.dart`). The dApp lists the sample wallet as an AppKit custom wallet (`wcflutterwallet-internal://`, `com.walletconnect.flutterwallet.internal`) so it's on the modal's first screen.

`.maestro/` is tracked except the downloaded Pay flows (`pay_*.yaml`, `flows/pay_*.yaml`, `scripts/`).

**Running locally** (build and install both internal apps with a `PROJECT_ID` on a running emulator/simulator, then):

```bash
./scripts/run-maestro-connect-tests.sh
```

With more than one device up, pass `--device <serial|udid>` (Maestro refuses to guess). Use an API 34 emulator like CI: on Android 17 (API 37) the dApp's relay socket drops a few seconds after it goes to the background and doesn't come back, so the `personal_sign` response never arrives and the sign flows hang.

### Platform-Specific Code

- **Android**: Native code in `android/` directories
- **iOS**: Native code in `ios/` directories
- **Platform Channels**: Used for native functionality (e.g., `walletconnect_pay`)

### Yttrium Native Dependencies

Several packages depend on **Yttrium**, a Rust-based library that provides chain abstraction and payment functionality. Yttrium is consumed differently on each platform:

**Native Dependency Locations:**

| Package | iOS (Swift Package Manager) | iOS (CocoaPods, frozen) | Android (Gradle) |
|---------|-----------------------------|-------------------------|------------------|
| `reown_yttrium` | — (no `Package.swift`) | `packages/reown_yttrium/ios/reown_yttrium.podspec` → `YttriumWrapper` | `packages/reown_yttrium/android/build.gradle` |
| `reown_yttrium_utils` | `packages/reown_yttrium_utils/ios/reown_yttrium_utils/Package.swift` → vendored `YttriumUtils` (release assets) | `packages/reown_yttrium_utils/ios/reown_yttrium_utils.podspec` → `YttriumUtilsWrapper` 0.10.59 | `packages/reown_yttrium_utils/android/build.gradle` |
| `walletconnect_pay` | `packages/walletconnect_pay/ios/walletconnect_pay/Package.swift` → `yttrium` package, `Yttrium` product | `packages/walletconnect_pay/ios/walletconnect_pay.podspec` → `YttriumWrapper` 0.10.59 | `packages/walletconnect_pay/android/build.gradle` → `yttrium-wcpay` |

**Yttrium Releases:** https://github.com/reown-com/yttrium/releases

**IMPORTANT:** iOS and Android use different Yttrium artifacts with potentially different versions. Always ensure both platforms are using compatible versions that include the required API features.

**CocoaPods is frozen.** CocoaPods trunk is read-only since 2026-12-02, and Yttrium no longer publishes pods. `YttriumWrapper` and `YttriumUtilsWrapper` stay at 0.10.59 (the last versions on trunk), so newer Yttrium versions reach iOS only through Swift Package Manager. The SPM and pod versions differ on purpose; don't bump the podspec pins. Plugin Swift code must keep compiling against both (`#if canImport(YttriumWrapper)` / `#if canImport(YttriumUtilsWrapper)`).

**YttriumUtils is not in the `yttrium` Swift package** (since 0.10.61): SPM downloads every binary target of a package, so shipping Utils there made every Pay-only app download it (~450 MB). Each release instead attaches `libyttrium-utils.xcframework.zip`, its `.sha256` and the matching `YttriumUtils.swift` bindings. `reown_yttrium_utils` declares the binary target itself and vendors the Swift file in `ios/reown_yttrium_utils/Sources/YttriumUtils/`. The binary and the Swift file must come from the same release, or uniffi fails at runtime with `apiChecksumMismatch`.

### Updating Yttrium Versions

#### Step 1: Update Android (Gradle)

Edit the `build.gradle` file for the relevant package and change the version in the `implementation` line:

| Package | File | Dependency |
|---------|------|------------|
| `reown_yttrium` | `packages/reown_yttrium/android/build.gradle` | `com.github.reown-com.yttrium:yttrium:X.Y.Z` |
| `reown_yttrium_utils` | `packages/reown_yttrium_utils/android/build.gradle` | `com.github.reown-com.yttrium:yttrium-utils:X.Y.Z` |
| `walletconnect_pay` | `packages/walletconnect_pay/android/build.gradle` | `com.github.reown-com.yttrium:yttrium-wcpay:X.Y.Z` |

Android artifacts are hosted on **JitPack** and are usually available immediately after a GitHub release.

#### Step 2: Update iOS (Swift Package Manager)

Run the helper from the repo root:

```bash
./scripts/update-yttrium.sh X.Y.Z
```

It reads only the release assets (never the git tag) and:
- sets `exact: "X.Y.Z"` for the `yttrium` package in `walletconnect_pay`'s `Package.swift`;
- rewrites the `YttriumUtilsXCFramework` URL and checksum (from the `.sha256` asset) in `reown_yttrium_utils`' `Package.swift`;
- replaces the vendored `YttriumUtils.swift` with the same release's asset;
- downloads the Utils zip and checks it against the `.sha256` (pass `--skip-zip-check` to skip the ~450 MB download).

It never touches the podspecs. Keep both `Package.swift` files on the same Yttrium release: the sample wallet links both, and Yttrium builds and releases them together.

Then build the sample wallet with SPM enabled to check the result (it uses both plugins):

```bash
cd packages/reown_walletkit/example
flutter build ios --simulator --debug --flavor internal --dart-define="PROJECT_ID=..."
```

**Common Pitfalls:**
- Swift Package Manager needs unique target names across the app's package graph. `yttrium` 0.10.59 and earlier still declare a `YttriumUtils` target, which clashes with `reown_yttrium_utils`' own, so `walletconnect_pay` can't go back below 0.10.61 while `reown_yttrium_utils` vendors Utils.
- iOS and Android use different Yttrium artifacts with potentially different versions. Always ensure both platforms are using compatible versions that include the required API features.
- If a feature works on Android but not iOS (or vice versa), check that both platforms are using the same Yttrium version. On iOS, also check whether the app builds with SPM or CocoaPods: CocoaPods is on 0.10.59.

#### Step 3: Update Dart Models (if API changed)

If the Yttrium/Pay API adds new fields, update the corresponding Dart model in `packages/walletconnect_pay/lib/models/walletconnect_pay_models.dart` and regenerate:

```bash
cd packages/walletconnect_pay
sh generate_files.sh
```

### Local Yttrium Development

To test local Yttrium builds before publishing:

#### Android

1. Build Yttrium locally and publish to Maven local (`~/.m2/repository`)
2. In the example app's `build.gradle` (`packages/reown_walletkit/example/android/app/build.gradle`), exclude the published artifact and add your local one:

```gradle
configurations.all {
    exclude group: 'com.github.reown-com.yttrium', module: 'yttrium-utils'
}

dependencies {
    implementation 'com.github.reown-com:yttrium-utils:unspecified'
}
```

**Note:** The local Maven artifact uses a different group ID (`com.github.reown-com`) than the published one (`com.github.reown-com.yttrium`). A simple `resolutionStrategy.force` won't work because the group IDs differ.

#### iOS

With Swift Package Manager, point `reown_yttrium_utils`' `YttriumUtilsXCFramework` target at a local build (`.binaryTarget(name:path:)`, e.g. `target/ios-utils/libyttrium-utils.xcframework` in the Yttrium repo) and copy that build's `yttrium.swift` bindings over `Sources/YttriumUtils/YttriumUtils.swift`. For `walletconnect_pay`, replace the `yttrium` package with `.package(path: "/path/to/yttrium")` after running Yttrium's `scripts/set-up-local-swift-package.sh`. Don't commit either.

With CocoaPods:

1. In the Yttrium repo, modify the podspec (e.g. `YttriumUtilsWrapper.podspec`) to use local paths:

```ruby
spec.source = { :path => "." }
spec.vendored_frameworks = "target/ios-utils/libyttrium-utils.xcframework"
spec.source_files = "platforms/swift/Sources/YttriumUtils/**/*.swift"
```

2. In the example app's Podfile (`packages/reown_walletkit/example/ios/Podfile`), add a local pod override:

```ruby
pod 'YttriumUtilsWrapper', :path => '/path/to/yttrium/repo'
```

3. Run `pod install` in the example app's `ios/` directory

### Code Style

- Follow Flutter/Dart style guide
- Use `dart format` for consistent formatting
- Follow `flutter_lints` recommendations
- Maximum line length: 80 characters (preferred)

## Versioning/Publishing Mechanism

### Version Format

Semantic versioning: `MAJOR.MINOR.PATCH`
- **MAJOR**: Breaking changes
- **MINOR**: New features (backward compatible)
- **PATCH**: Bug fixes

### Publishing Workflow

1. **Manual Trigger**: GitHub Actions workflow `publish-packages.yml`
2. **Package Selection**: Choose which packages to publish
3. **Branch Creation**: Creates `publish_workflow_<run_number>` branch
4. **Dependency Updates**: Automatically updates dependent packages
5. **Code Generation**: Runs `generate_files.sh` for each package
6. **Dry Run**: Validates package before publishing
7. **Publish**: Publishes to pub.dev
8. **Wait**: Waits for package availability
9. **PR Creation**: Creates PR with dependency updates

### Publishing Dependencies

Packages must be published in dependency order:

1. Independent packages first (can run in parallel):
   - `reown_yttrium`, `walletconnect_pay`, `reown_cli`, `pos_client`
2. Foundation package: `reown_core` (waits for `reown_yttrium`)
3. Protocol package: `reown_sign` (waits for `reown_core`)
4. Application packages (can run in parallel after `reown_sign`):
   - `reown_appkit` (depends on `reown_core`, `reown_sign`)
   - `reown_walletkit` (depends on `reown_core`, `reown_sign`, `walletconnect_pay`)

The workflow automatically:
- Updates `pubspec.yaml` with new dependency versions
- Commits changes to the release branch
- Creates a PR for review

### Pre-Publishing Checklist

- [ ] Update version in `pubspec.yaml`
- [ ] Run `generate_files.sh`
- [ ] Run tests: `flutter test`
- [ ] Run analyzer: `flutter analyze`
- [ ] Update CHANGELOG.md (if applicable)
- [ ] Convert to pub dependencies: `convert_to_pub_deps.sh`
- [ ] Verify package: `flutter pub publish --dry-run`

### Post-Publishing

- Verify package on pub.dev
- Update documentation if needed
- Tag release in GitHub (if applicable)
- Monitor for issues

## Common Tasks

### Adding a New Package

1. Create directory: `packages/new_package/`
2. Create `pubspec.yaml` with dependencies
3. Add `generate_files.sh` script
4. Add to `scripts/generate_all.sh`
5. Add to publishing workflow if needed

### Modifying Models

1. Update model class (with annotations)
2. Run `generate_files.sh`
3. Update tests if needed
4. Verify generated code compiles

### Debugging

- Use `Logger` from `logger` package
- Set log level in `ReownCore` initialization
- Check WebSocket connections via relay URL
- Verify storage with secure storage inspector

### Performance

- Use `ListView.builder` for long lists
- Cache network images with `cached_network_image`
- Avoid expensive operations in `build()` methods
- Use `const` constructors where possible

## Resources

- **Flutter Documentation**: https://docs.flutter.dev
- **Dart Documentation**: https://dart.dev
- **Reown Documentation**: https://docs.reown.com
- **WalletConnect Protocol**: https://docs.walletconnect.com
- **pub.dev**: https://pub.dev

## Support

For issues or questions:
- GitHub Issues: https://github.com/reown-com/reown_flutter/issues
- Documentation: https://docs.reown.com
- Community: Check Reown Discord/community channels

## Pull Requests

- Opening a PR or refreshing its description: `/pr-handoff` (`.claude/skills/pr-handoff/`), which writes the agent blocks through `/visual-recap`.
- `Why`, `Decisions`, `Worth looking at` and the Breaking change checkbox in `.github/pull_request_template.md` are author-owned. Never write them unless the author supplies or approves the exact text in the current conversation.
