## 1.4.2

- Emit EIP-55 checksummed addresses in SIWE messages, including uppercase `0X` prefixes. Verification still accepts a signature over the address exactly as it was received.
- Resolve the verify context for link mode messages to `unknown` with an empty origin. Link mode messages are not attested by the Verify service, so link mode requests report `unknown` validation.
- Leave the verify context `origin` empty when `validation` is `unknown`, aligning with the Swift and Kotlin SDKs.
- Stamp SIWE / CACAO `iat` with real UTC instead of labeling local wall-clock time as `Z`.
- Parse SIWE `Chain ID` from the structured field so a statement that mentions another chain does not change `personal_sign` routing.

## 1.4.1

- Dependency updates (`reown_core` 1.5.1).

## 1.4.0

- Collect Stellar TVF transaction hashes (`stellar_signXDR`, `stellar_signAndSubmitXDR`) in the sign engine.

## 1.3.9

- Dependency updates

## 1.3.8

- Minor improvements

## 1.3.7

- Analytics enhancements

## 1.3.4

- Security Improvements

## 1.3.1

- Bug fixes

## 1.3.0

- LICENSE UPDATE

## 1.2.0

- New relay methods for latency improvements

## 1.1.8

- Required namespaces deprecation

## 1.1.7+2

- Bug fix #205

## 1.1.7+1

- General security improvements and verify API V4 readiness

## 1.1.6+1

- Fix an error where transaction data was missing 0x prefix

## 1.1.6

- Removed unnecessary methods

## 1.1.5

- Link Mode enhancements

## 1.1.4+1

- Dependency updates

## 1.1.4

- Dependency updates

## 1.1.3

- Core Update

## 1.1.2

- General security improvements and verify API V4 readiness
- Core Update

## 1.1.1

- Core Update

## 1.1.0

- Update to flutter version 3.24.5
- Dependency updates
- Important bug fixes

## 1.0.4

- Minor change

## 1.0.3

- Core Update

## 1.0.2

- Minor change

## 1.0.1

- Minor change

## 1.0.0

Initial release.