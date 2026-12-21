## 1.2.1

- iOS: bumped Yttrium to 0.10.61 for Swift Package Manager. Yttrium 0.10.61 no longer ships the YttriumUtils binary target, so apps that use this plugin through Swift Package Manager stop downloading it (about 450 MB). CocoaPods keeps YttriumWrapper 0.10.59, the last version published to trunk.

## 1.2.0

- iOS: add Swift Package Manager support. The plugin now ships `ios/walletconnect_pay/Package.swift` (Yttrium 0.10.59) and still ships the podspec (YttriumWrapper 0.10.59), so apps work with either dependency manager.
- Allowed `package_info_plus` 10.x (#435).
- Android: support AGP 9 built-in Kotlin. The plugin applies the Kotlin Gradle Plugin only when the app
  doesn't use built-in Kotlin (AGP 8, or `android.builtInKotlin=false`), and no longer pins AGP 8 and
  Kotlin 1.8.22 in its own `buildscript`.

## 1.1.0

- Bump yttrium-wcpay to 0.10.60 (Android) / YttriumWrapper 0.10.59 (iOS).
- ConfirmPaymentRequest: new `data` field for wallet RPC results — elements may be plain strings or JSON objects (e.g. TRON's raw_data_hex + signature payload). `signatures` is deprecated and used as fallback when `data` is null.
- Fixed jniLibs pickFirsts to reference libuniffi_yttrium_wcpay.so.

## 1.0.2

- Sanitized quoted Windows OS version strings returned by WalletconnectPayUtils.getOS().

## 1.0.1

- Added WebView-based payment data collection
- Added per-option payment data collection
- Fixed WalletConnect Pay metadata handling
- Yttrium updates

## 1.0.0

- Official Flutter plugin for WalletConnect Pay

