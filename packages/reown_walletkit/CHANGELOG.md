## 1.5.3

- Removed Flutter tool output that was published by mistake at the package root (`android/local.properties`, `android/.../GeneratedPluginRegistrant.java`, `ios/Flutter/Generated.xcconfig`, `ios/Flutter/flutter_export_environment.sh`, `ios/Flutter/ephemeral/`, `ios/Runner/GeneratedPluginRegistrant.{h,m}`). The package has no native code; no API or behavior change.

## 1.5.2

- Dependency updates (`reown_core` 1.5.2, `reown_sign` 1.4.2): verify context fixes for link mode and Verify v2 attestation validation.

## 1.5.1

- Updated `walletconnect_pay` to 1.1.0: `ConfirmPaymentRequest.data` carries wallet RPC results as plain strings or JSON objects (e.g. TRON's `raw_data_hex` + `signature` confirm payload); `signatures` is deprecated and used as fallback.
- Dependency updates (`reown_core` 1.5.1, `reown_sign` 1.4.1).

## 1.5.0

- Stellar TVF support (transaction hash reporting for `stellar_signXDR` / `stellar_signAndSubmitXDR`) via reown_core 1.5.0 and reown_sign 1.4.0.

## 1.4.1

- Dependency updates (`walletconnect_pay`, `reown_yttrium`)
- Updated `reown_core` to 1.4.0 — `flutter_secure_storage` v10 (existing data
  auto-migrates; raises the minimum Android SDK to 23)

## 1.4.0

- Support for WalletConnectPay

## 1.3.9

- Dependency updates

## 1.3.8

- One Click Auth for non-EVM chains

## 1.3.7

- Analytics enhancements

## 1.3.5

- Security Improvements

## 1.3.2

- Remove Yttrium dependency

## 1.3.1

- Bug fixes

## 1.3.0

- LICENSE UPDATE
- Flutter SDK upgrade to 3.35.1

## 1.2.0

- New relay methods for latency improvements

## 1.1.6+2

- Bug fix #205

## 1.1.6+1

- Dependency updates

## 1.1.6

- General security improvements and verify API V4 readiness

## 1.1.5+1

- Sign SDK update

## 1.1.5

- Link Mode enhancements

## 1.1.4+1

- Core dependency update

## 1.1.4

- Chain Abstraction Experimental APIs

## 1.1.3

- Core and Sign Update

## 1.1.2

- General security improvements and verify API V4 readiness
- Core and Sign Update

## 1.1.0

- Update to flutter version 3.24.5
- Dependency updates

## 1.0.3

- Minor dependency update

## 1.0.1

- Update readme

## 1.0.0

- Initial release