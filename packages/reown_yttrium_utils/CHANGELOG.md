## 0.0.5

- iOS (Swift Package Manager): Yttrium 0.10.61 no longer ships a YttriumUtils product, so the plugin's `Package.swift` now declares it: the `libyttrium-utils.xcframework.zip` binary from the 0.10.61 release assets, plus that release's `YttriumUtils.swift` bindings, vendored in `Sources/YttriumUtils`. `scripts/update-yttrium.sh` updates both together, along with `walletconnect_pay`'s Yttrium version.
- iOS (CocoaPods): stays on YttriumUtilsWrapper 0.10.59, the last version published to trunk.
- Marked as `publish_to: none`; the package is used only by the sample wallet.

## 0.0.4

- iOS: add Swift Package Manager support. The plugin now ships `ios/reown_yttrium_utils/Package.swift` and still ships the podspec, so apps work with either dependency manager.
- iOS: bumped Yttrium Utils to 0.10.59 (YttriumUtilsWrapper pod and Swift package), the same Yttrium version `walletconnect_pay` uses. Swift Package Manager resolves one Yttrium version per app.
- Android: support AGP 9 built-in Kotlin. The plugin applies the Kotlin Gradle Plugin only when the app
  doesn't use built-in Kotlin (AGP 8, or `android.builtInKotlin=false`), and no longer pins AGP 8 and
  Kotlin 1.8.22 in its own `buildscript`.

## 0.0.3

- Bumped Yttrium Utils to 0.10.58 (Android) / 0.10.57 (iOS).
- Raised the minimum Android SDK to 23 to align with `reown_core`'s
  `flutter_secure_storage` v10 dependency.

## 0.0.2

- LICENSE UPDATE

## 0.0.1

- Initial release with methods:
  - erc20TokenBalance()
  - estimateFees()
  - prepareDetailed()
  - execute()
