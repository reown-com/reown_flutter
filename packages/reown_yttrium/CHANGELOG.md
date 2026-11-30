## 0.0.4

- Android: support AGP 9 built-in Kotlin. The plugin applies the Kotlin Gradle Plugin only when the app
  doesn't use built-in Kotlin (AGP 8, or `android.builtInKotlin=false`), and no longer pins AGP 8 and
  Kotlin 1.8.22 in its own `buildscript`.

## 0.0.3

- Bumped Yttrium to 0.10.58 (Android) / 0.10.57 (iOS).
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
