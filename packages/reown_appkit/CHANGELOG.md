## 2.0.0

### Breaking changes

- **Removed Coinbase Wallet support (`coinbase_wallet_sdk`).** The Coinbase Wallet Mobile SDK is no longer maintained ([coinbase/wallet-mobile-sdk#10](https://github.com/coinbase/wallet-mobile-sdk/issues/10), [#13](https://github.com/coinbase/wallet-mobile-sdk/issues/13)), ships only through CocoaPods (read-only from December 2, 2026) and no longer builds with Android Gradle Plugin 9. Coinbase Wallet doesn't support WalletConnect, so it's no longer listed in the modal (all wallets, search, installed, featured, included and recent wallets). Users with a stored Coinbase Wallet session are disconnected on update (`onModalDisconnect` is emitted).
- Removed `coinbaseData` from the `ReownAppKitModalSession` constructor and `copyWith`, and `getCoinbaseWalletObject()` from `IExplorerService`.
- Deprecated `ReownAppKitModalConnector.coinbase`, `ReownAppKitModalConnector.isCoinbase` and `ReownAppKitModalWalletInfo.isCoinbase`. They're never used and always `false`, and will be removed in 3.0.0.
- `onModalError` no longer emits `Coinbase Wallet Error`.

### Migration

**iOS (required, otherwise the app won't compile):** in `ios/Runner/AppDelegate.swift`, remove `import CoinbaseWalletSDK` and every `CoinbaseWalletSDK` call (`CoinbaseWalletSDK.isConfigured`, `CoinbaseWalletSDK.shared.handleResponse(url)`), in `application(_:open:options:)`, `application(_:continue:restorationHandler:)` or your scene delegate:

```diff
 import UIKit
 import Flutter
-import CoinbaseWalletSDK

 override func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey : Any] = [:]) -> Bool {
-    if #available(iOS 13.0, *) {
-        if (CoinbaseWalletSDK.isConfigured == true) {
-            if (try? CoinbaseWalletSDK.shared.handleResponse(url)) == true {
-                return true
-            }
-        }
-    }
     return super.application(app, open: url, options: options)
 }
```

Then run `pod install` in `ios/`, or move the app to Swift Package Manager.

**Optional cleanup:**

- `ios/Runner/Info.plist`: remove `cbwallet` from `LSApplicationQueriesSchemes`.
- `android/build.gradle`: remove any `coinbase_wallet_sdk` workaround (e.g. the AGP 9 `compileSdkVersion` patch).
- Remove the Coinbase Wallet ID (`fd20dc426fb37566d803205b19bbc1d4096b248ac04548e3cfb6b3a38bd033aa`) from `featuredWalletIds` / `includedWalletIds`. It's ignored now.

## 1.9.3

- Phantom: open connect, sign and disconnect requests through `https://phantom.com/ul/v1/...` universal links instead of `phantom.app`. Phantom no longer serves an Apple app-site association for `phantom.app`, so on iOS those links opened the browser and never returned to the dApp. Cached Phantom listings also pick up the new host.
- Phantom: always build requests from the universal link, as Phantom's docs require. The unused custom-scheme (`phantom://`) path, which would have thrown a `FormatException`, is removed.

## 1.9.2

- Dependency updates (`reown_core` 1.5.3, `reown_sign` 1.4.3): fixed Verify v2 always resolving to `unknown` ([#458](https://github.com/reown-com/reown_flutter/issues/458), regression from [#444](https://github.com/reown-com/reown_flutter/pull/444)).

## 1.9.1

- Dependency updates (`reown_core` 1.5.2, `reown_sign` 1.4.2): verify context fixes for link mode and Verify v2 attestation validation.
- Show the Magic approve page from `ReownAppKitModal` when social login SIWE asks for `personal_sign`, so verification can run without keeping `AppKitModalAccountButton` mounted.
- Handle Magic Farcaster login requests from `ReownAppKitModal` so `AppKitModalAccountButton` no longer depends on `IMagicService` or `IWidgetStack`.
- Stamp SIWE `iat` with real UTC instead of labeling local wall-clock time as `Z`.

## 1.9.0

- Stellar TVF support via reown_core 1.5.0 and reown_sign 1.4.0.

## 1.8.4

- Fixed wallet install detection
- Fixed modal close guard
- Updated `reown_core` to 1.4.0 — `flutter_secure_storage` v10 (existing data
  auto-migrates; raises the minimum Android SDK to 23)

## 1.8.3

- Enabled Coinbase exchange in Deposit With Exchange flow

## 1.8.2

- Improved deposit-exchange flow

## 1.8.1

- Added transaction hash support to deposit-exchange status results
- Fixed recipient address priority in exchange flow

## 1.8.0

- Deposit From Exchange enhancement: Swapping/Bridging tokens if needed

## 1.7.7

- Enabled Wallet Features for all wallets (EVM and Solana). You can now send and receive directly from AppKit
- Bug fixes and improvements

## 1.7.6

- Solflare and Phantom bugfix

## 1.7.5

- Bug fix on Deposit From Exchange

## 1.7.4

- One Click Auth for non-EVM chains

## 1.7.3

- New onDepositSuccess event for `Deposit From Exchange` feature

## 1.7.2

- Performance improvements

## 1.7.1

- Analytics enhancements

## 1.7.0

- NEW FEATURE: Deposit From Exchange

## 1.6.2

- Security Improvements

## 1.6.1

- Bug fix #230

## 1.6.0

- LICENSE UPDATE
- Flutter SDK upgrade to 3.35.1
- Dependency updates
- Solflare Wallet support
- Bug fixes

## 1.5.0

- New relay methods for latency improvements

## 1.4.7

- Required namespaces deprecation

## 1.4.6+1

- Dependency updates

## 1.4.6

- Fix an issue where disabling installed wallets wasn't working

## 1.4.5

- General security improvements and verify API V4 readiness

## 1.4.4

- Fix an error where transaction data was missing 0x prefix

## 1.4.3+1

- Custom Wallets!

## 1.4.3

- New Social Logins functionality: Enhanced reliability, added more social options
- Bug fixes

## 1.4.2+2

- Core dependency update
- Link Mode enhancements
- Bug fixes and enhancements

## 1.4.2+1

- Fix an bug where Phantom Wallet was not detected as installed

## 1.4.2

- Dependency updates
- Bug fixes

## 1.4.1

- Core and Sign Update

## 1.4.0

- Embedded Wallets Features (Send, Receive, Tokens list)
- Phantom Wallet support
- General security improvements and verify API V4 readiness
- Core and Sign Update

## 1.3.0

- Update to flutter version 3.24.5
- Dependency updates
- Reconnection and resubscription mechanism, specially for Android 15 that implemented a strict doze mode.

## 1.2.0

- Non-EVM Chains support
- Social Logins
- Bug fixes

## 1.0.1

- Updated Coinbase Wallet SDK to support Android Gradle Plugin 8

## 1.0.0

- Initial release.